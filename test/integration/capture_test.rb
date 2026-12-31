# frozen_string_literal: true

require "test_helper"

class CaptureTest < ActiveSupport::TestCase
  include FakeCompletions

  test "records a call with its response, usage and price" do
    stub_replies "Hello there", cost: 0.01
    record { RubyLLM.chat(model: MODEL).with_instructions("Be kind.").with_temperature(0.2).ask("Hi") }

    call = FlightRecorder::Call.sole
    assert_equal %w[system user], call.input_messages.pluck("role")
    assert_equal "Hello there", call.output
    assert_equal "Hi", call.prompt
    assert_equal [ "openai", MODEL, 0.2, false ], [ call.provider, call.model, call.temperature, call.streaming ]
    assert_equal [ 1, 1, BigDecimal("0.01") ], [ call.input_tokens, call.output_tokens, call.cost ]
    assert_match(/\Arun:/, call.trace_uid)
    assert call.replayable
  end

  test "links a tool run to the call that asked for it" do
    record_booking

    first, second = FlightRecorder::Call.oldest_first.to_a
    run = FlightRecorder::ToolRun.sole
    assert_equal [ run.tool_call_id ], first.tool_call_ids
    assert_empty second.tool_call_ids
    assert_equal [ "booking", { "city" => "Berlin" }, "Booked in Berlin" ], [ run.name, run.arguments, run.result ]
    assert_equal [ first.trace_uid ], [ second.trace_uid, run.trace_uid ].uniq
    assert_equal [ first, second ], first.turn_calls
  end

  test "records the agent name" do
    stub_replies tool_call(:booking, city: "Berlin"), "Booked."
    record { BookingAgent.new.ask("Book") }

    assert_equal [ "BookingAgent" ], FlightRecorder::Call.distinct.pluck(:agent_name)
    assert_equal "BookingAgent", FlightRecorder::ToolRun.sole.agent_name
  end

  test "records a streamed answer once and whole" do
    stub_replies "One two three"
    chunks = []
    record { RubyLLM.chat(model: MODEL).ask("Count") { |chunk| chunks << chunk.content } }

    call = FlightRecorder::Call.sole
    assert_operator chunks.size, :>, 1
    assert call.streaming
    assert_equal "One two three", call.output
  end

  test "records every fallback attempt as its own call" do
    stub_replies RubyLLM::ServerError.new("Overloaded"), "From the fallback"
    answer = record { RubyLLM.chat(model: MODEL).with_fallbacks(OTHER_MODEL).ask("Hi") }

    failed, succeeded = FlightRecorder::Call.oldest_first.to_a
    assert_equal "From the fallback", answer.content
    assert_equal [ MODEL, "RubyLLM::ServerError", nil ], [ failed.model, failed.error_class, failed.response ]
    assert_equal [ OTHER_MODEL, nil ], [ succeeded.model, succeeded.error_class ]
    assert_equal failed.trace_uid, succeeded.trace_uid
  end

  test "records concurrent tools in one trace" do
    chat = fake_chat.with_tools(Booking).with_tool_options(concurrency: :threads)
    stub_completions tool_calls([ "booking", { city: "Berlin" } ], [ "booking", { city: "Paris" } ]),
                     { role: "assistant", content: "Both booked." }
    record { chat.ask("Book both") }

    runs = FlightRecorder::ToolRun.all
    assert_equal [ "Booked in Berlin", "Booked in Paris" ], runs.map(&:result).sort
    assert_equal 2, FlightRecorder::Call.count
    assert_equal [ first_call.trace_uid ], runs.map(&:trace_uid).uniq
    assert_equal first_call.tool_call_ids.sort, runs.map(&:tool_call_id).sort
  end

  test "keeps one trace for a persisted chat across requests" do
    stub_replies "First", "Second"
    id = Chat.create!(model: MODEL).tap { |chat| record { chat.ask("One") } }.id
    record { Chat.find(id).ask("Two") }

    assert_equal [ "chat:#{id}" ], FlightRecorder::Call.distinct.pluck(:trace_uid)
    assert_equal 2, FlightRecorder::Call.count
  end

  test "joins the calls of a workflow in one trace" do
    stub_replies "Yes"
    record do
      RubyLLM.workflow("support", id: "ticket-7") { 2.times { RubyLLM.chat(model: MODEL).ask("Hi") } }
    end

    assert_equal [ "workflow:ticket-7" ], FlightRecorder::Call.distinct.pluck(:trace_uid)
  end

  test "separates chats, and a branched chat from its original" do
    stub_replies "Yes"
    record do
      chat = RubyLLM.chat(model: MODEL)
      2.times { chat.ask("Hi") }
      chat.dup.ask("Hi")
      RubyLLM.chat(model: MODEL).ask("Hi")
    end

    assert_equal [ 1, 1, 2 ], FlightRecorder::Call.group(:trace_uid).count.values.sort
  end

  test "records a tool error and lets it continue as before" do
    Booking.error = ArgumentError.new("No tables")
    stub_replies tool_call(:booking, city: "Berlin"), "Sorry"
    error = assert_raises(ArgumentError) { booking_chat.ask("Book") }
    perform_enqueued_jobs

    run = FlightRecorder::ToolRun.sole
    assert_equal "No tables", error.message
    assert_equal [ "ArgumentError", "No tables", nil, false ],
                 [ run.error_class, run.error_message, run.result, run.replayable ]
  end

  test "marks a call with an attachment as non-replayable" do
    stub_replies "Nice"
    record { RubyLLM.chat(model: MODEL).ask("Look", with: __FILE__) }

    call = FlightRecorder::Call.sole
    assert_not call.replayable
    assert_equal 1, call.input_messages.last["attachments"]
    assert_match(/attachment/, call.replay_blocker)
  end

  test "marks a call with a cut string as non-replayable" do
    FlightRecorder.config.max_content_bytes = 10
    stub_replies "Short"
    record { RubyLLM.chat(model: MODEL).ask("é" * 20) }

    call = FlightRecorder::Call.sole
    assert_equal "é" * 5, call.prompt
    assert_match(/max_content_bytes/, call.replay_blocker)
  end

  test "stores text a database rejects" do
    stub_replies "Fine"
    record { RubyLLM.chat(model: MODEL).ask("null\0 byte") }

    assert_equal "null byte", FlightRecorder::Call.sole.prompt
  end

  test "records nothing when it is off or the trace is not sampled" do
    stub_replies "Hi"
    FlightRecorder.config.enabled = false
    assert_no_enqueued_jobs { RubyLLM.chat(model: MODEL).ask("Hi") }

    FlightRecorder.config.enabled = true
    FlightRecorder.config.sample_rate = 0.0
    assert_no_enqueued_jobs { RubyLLM.chat(model: MODEL).ask("Hi") }
  end

  test "samples whole traces" do
    FlightRecorder.config.sample_rate = 0.5
    stub_replies "Hi"
    record { 40.times { RubyLLM.chat(model: MODEL).tap { |chat| 2.times { chat.ask("Hi") } } } }

    counts = FlightRecorder::Call.group(:trace_uid).count.values
    assert_equal [ 2 ], counts.uniq
    assert_includes 5..35, counts.size
  end
end
