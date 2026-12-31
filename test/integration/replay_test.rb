# frozen_string_literal: true

require "test_helper"

class ReplayTest < ActiveSupport::TestCase
  include FakeCompletions

  test "a side effect runs once when recorded and never when replayed" do
    call = record_booking
    assert_equal 1, Booking.runs.size

    stub_replies tool_call(:booking, city: "Berlin"), "Table booked in Berlin.", cost: 0.02
    replay = run_replay(call)

    assert_equal 1, Booking.runs.size
    assert_equal [ "succeeded", "Table booked in Berlin." ], [ replay.status, replay.output ]
    assert_equal [ 2, 2, BigDecimal("0.04") ], [ replay.input_tokens, replay.output_tokens, replay.cost ]
    assert_operator replay.duration_ms, :>=, 0
  end

  test "the replayed model sees the recorded history, schema and tool result" do
    call = record_booking(chat: booking_chat.with_instructions("Be brief."))
    stub_replies tool_call(:booking, city: "Berlin"), "Done"
    before = llm_requests.size
    run_replay(call)

    first, second = llm_requests.drop(before)
    assert_equal [ OTHER_MODEL ] * 2, [ first.model, second.model ]
    assert_equal %i[system user], first.input.map(&:role)
    assert_equal call.tool_definitions.sole["parameters"],
                 JSON.parse(first.options[:tools].values.sole.parameters_schema.to_json)
    assert_equal "Booked in Berlin", second.input.last.content
  end

  test "a changed tool argument ends as diverged" do
    call = record_booking
    stub_replies tool_call(:booking, city: "Paris"), "Booked in Paris"
    replay = run_replay(call)

    assert_equal "diverged", replay.status
    assert_equal({ "name" => "booking", "arguments" => { "city" => "Paris" } }, replay.divergence)
    assert_nil replay.output
    assert_equal 1, Booking.runs.size
  end

  test "a diverged call is saved even when another tool at once matches" do
    call = record_booking
    RubyLLM.config.ollama_api_base = FakeCompletions::BASE
    stub_completions tool_calls([ "booking", { city: "Berlin" } ], [ "booking", { city: "Rome" } ]),
                     { role: "assistant", content: "Booked both." }
    replay = call.replays.create!(uid: SecureRandom.uuid, model: "llama3.2", provider: "ollama")
    FlightRecorder::ReplayRunner.call(replay)

    assert_equal [ "diverged", { "city" => "Rome" } ], [ replay.status, replay.divergence&.fetch("arguments") ],
                 "#{replay.error_class}: #{replay.error_message}"
  end

  test "a replay of a later call starts from that point" do
    record_booking
    later = FlightRecorder::Call.oldest_first.last
    stub_replies "Your table is booked."
    replay = run_replay(later)

    assert_equal [ "succeeded", "Your table is booked." ], [ replay.status, replay.output ]
    assert_nil later.prompt
  end

  test "redacted arguments still match the tape" do
    call = record_booking(arguments: { city: "Berlin", email: "a@example.com" })
    stub_replies tool_call(:booking, city: "Berlin", email: "b@example.com"), "Done"

    assert_equal "succeeded", run_replay(call).status
  end

  test "a provider error is saved as failed" do
    call = record_booking
    stub_replies RubyLLM::ServerError.new("Down")
    replay = run_replay(call)

    assert_equal [ "failed", "RubyLLM::ServerError", "Down" ],
                 [ replay.status, replay.error_class, replay.error_message ]
  end

  test "an unknown model is saved as failed" do
    replay = run_replay(record_booking, model: "no-such-model")
    assert_equal [ "failed", "RubyLLM::ModelNotFoundError" ], [ replay.status, replay.error_class ]
  end

  test "a replay stops after the allowed rounds" do
    FlightRecorder.config.replay_max_rounds = 2
    call = record_booking
    stub_replies tool_call(:booking, city: "Berlin")
    before = llm_requests.size
    run_replay(call)

    assert_operator llm_requests.size - before, :<=, 3
  end

  test "a replay is refused when a tool result is incomplete" do
    FlightRecorder.config.max_content_bytes = 40
    Booking.result = "x" * 100
    call = record_booking
    before = llm_requests.size
    replay = run_replay(call)

    assert_equal [ "failed", "FlightRecorder::NonReplayableError" ], [ replay.status, replay.error_class ]
    assert_equal before, llm_requests.size
  end

  test "a job delivered twice calls the model once" do
    call = record_booking
    replay = call.replays.create!(uid: SecureRandom.uuid, model: OTHER_MODEL)
    stub_replies "Done"
    before = llm_requests.size
    2.times { FlightRecorder::ReplayJob.perform_now(FlightRecorder::Replay.find(replay.id)) }

    assert_equal 1, llm_requests.size - before
    assert_equal "succeeded", replay.reload.status
  end

  test "a replay does not record itself" do
    call = record_booking
    stub_replies "Done"
    assert_no_enqueued_jobs { run_replay(call) }
  end

  test "a stored answer is redacted like a recording" do
    FlightRecorder.config.redactor = ->(text) { text.gsub("555", "[PHONE]") }
    call = record_booking
    stub_replies "Call 555"

    assert_equal "Call [PHONE]", run_replay(call).output
  end

  test "the comparison covers the recorded turn, not the whole trace" do
    chat = booking_chat
    call = record_booking(chat:)
    stub_replies "Welcome", cost: 5
    record { chat.ask("Thanks") }
    stub_replies "Done", cost: 0.03

    comparison = FlightRecorder::Comparison.new(run_replay(call))
    assert_equal [ "Booked.", BigDecimal("0.02"), 2 ], comparison.recorded.to_h.values_at(:output, :cost, :calls_count)
    assert_equal [ "Done", BigDecimal("0.03") ], comparison.replayed.to_h.values_at(:output, :cost)
  end
end
