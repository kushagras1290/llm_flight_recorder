# frozen_string_literal: true

require "test_helper"

class CaseTest < ActiveSupport::TestCase
  EXPECTED = "Says the table is booked"

  test "an exported case loads with safe_load_file" do
    call = record_booking(chat: booking_chat.with_instructions("Secret prompt"))
    test_case = FlightRecorder::CaseExporter.call(call, name: "berlin", expected_output: EXPECTED)

    in_dataset(FlightRecorder::CaseExporter.to_yaml(test_case)) do |path|
      loaded = YAML.safe_load_file(path).fetch("cases").sole
      assert_equal [ "berlin", EXPECTED ], loaded.values_at("name", "expected_output")
      assert_equal [ { "role" => "user", "content" => "Book a table" } ], loaded.dig("inputs", "messages")
      assert_equal [ { "name" => "booking", "arguments" => { "city" => "Berlin" }, "result" => "Booked in Berlin" } ],
                   loaded.dig("inputs", "tape")
      assert_equal call.uid, loaded.dig("metadata", "recorded_call")
      assert_not_includes path.read, "Secret prompt"
    end
  end

  test "text that looks like YAML survives the round trip" do
    tricky = "- yes\n: *a &b !ruby/object:Object {}\n---\n\ttab \u{1F600} 'q' \"d\"\n  "
    Booking.result = tricky
    call = record_booking
    test_case = FlightRecorder::CaseExporter.call(call, name: "no", expected_output: tricky)

    loaded = YAML.safe_load(FlightRecorder::CaseExporter.to_yaml(test_case)).fetch("cases").sole
    assert_equal test_case, loaded
    assert_equal tricky, loaded.dig("inputs", "tape", 0, "result")
  end

  test "a case needs a name and an expected output" do
    call = record_booking
    assert_raises(FlightRecorder::ExportError) { FlightRecorder::CaseExporter.call(call, name: " ", expected_output: "x") }
    assert_raises(FlightRecorder::ExportError) { FlightRecorder::CaseExporter.call(call, name: "x", expected_output: nil) }
  end

  test "an incomplete recording is not exported" do
    Booking.result = "x" * 100
    FlightRecorder.config.max_content_bytes = 40
    call = record_booking
    assert_raises(FlightRecorder::NonReplayableError) do
      FlightRecorder::CaseExporter.call(call, name: "x", expected_output: "y")
    end
  end

  test "append keeps comments and existing cases" do
    test_case = FlightRecorder::CaseExporter.call(record_booking, name: "berlin", expected_output: EXPECTED)
    [ "# Ours\ncases:\n  - name: old # keep\n    inputs: hi\n", "cases:\n- name: old\n  inputs: hi" ].each do |existing|
      in_dataset(existing) do |path|
        FlightRecorder::CaseExporter.append(path, test_case)
        assert path.read.start_with?(existing.chomp)
        assert_equal %w[old berlin], YAML.safe_load_file(path)["cases"].pluck("name")
        assert_raises(FlightRecorder::ExportError) { FlightRecorder::CaseExporter.append(path, test_case) }
      end
    end
  end

  test "append creates a missing file and leaves an unknown layout alone" do
    test_case = FlightRecorder::CaseExporter.call(record_booking, name: "berlin", expected_output: EXPECTED)
    Dir.mktmpdir do |directory|
      path = Pathname(directory).join("evals/new.yml")
      FlightRecorder::CaseExporter.append(path, test_case)
      assert_equal [ test_case ], YAML.safe_load_file(path)["cases"]
    end

    [ "cases: [{name: a, inputs: b}]\n", "cases:\n  - name: a\nname: later\n", "- just a list\n", "a: [" ].each do |text|
      in_dataset(text) do |path|
        assert_raises(FlightRecorder::ExportError) { FlightRecorder::CaseExporter.append(path, test_case) }
        assert_equal text, path.read
      end
    end
  end

  test "a case runs the current agent on recorded results" do
    inputs = exported_inputs
    stub_replies tool_call(:booking, city: "Berlin"), "Table booked."
    agent = BookingAgent.new
    result = nil
    assert_no_enqueued_jobs { result = FlightRecorder::CaseRunner.call(agent, inputs) }

    assert_same agent, result
    assert_equal "Table booked.", agent.messages.last.content
    assert_equal "You book tables.", agent.messages.first.content
    assert_equal 1, Booking.runs.size
  end

  test "a case that asks for an unrecorded call is an error" do
    inputs = exported_inputs
    stub_replies tool_call(:booking, city: "Rome"), "Booked."
    error = assert_raises(FlightRecorder::DivergenceError) { FlightRecorder::CaseRunner.call(BookingAgent.new, inputs) }

    assert_equal({ "name" => "booking", "arguments" => { "city" => "Rome" } }, error.divergence)
    assert_equal 1, Booking.runs.size
  end

  test "a case accepts a persisted chat" do
    inputs = exported_inputs
    stub_replies tool_call(:booking, city: "Berlin"), "Table booked."
    chat = Chat.create!(model: MODEL).with_tools(Booking)
    FlightRecorder::CaseRunner.call(chat, inputs)

    assert_equal 1, Booking.runs.size
  end

  test "the tool of an MCP server is answered from the recording" do
    Dir.mktmpdir do |directory|
      log = File.join(directory, "runs")
      command = [ RbConfig.ruby, File.expand_path("../support/mcp_server.rb", __dir__), log ]
      server = Class.new(RubyLLM::MCP) do
        def self.name = "Travel"
        command(*command)
      end
      flight = ->(city) { tool_call(:book, city:) }

      stub_replies flight.("Berlin"), "Booked."
      perform_enqueued_jobs { RubyLLM.chat(model: MODEL).with_mcp(server).ask("Book a flight") }
      assert_equal 1, File.readlines(log).size, "The recorded chat runs the real tool"
      inputs = FlightRecorder::CaseExporter.call(FlightRecorder::Call.oldest_first.first, name: "x", expected_output: "y")["inputs"]

      stub_replies flight.("Berlin"), "Table booked."
      chat = RubyLLM.chat(model: MODEL).with_mcp(server)
      FlightRecorder::CaseRunner.call(chat, inputs)
      assert_equal "Table booked.", chat.messages.last.content
      assert_equal "Really booked", chat.messages.find(&:tool_result?).content

      stub_replies flight.("Rome"), "Booked."
      assert_raises(FlightRecorder::DivergenceError) do
        FlightRecorder::CaseRunner.call(RubyLLM.chat(model: MODEL).with_mcp(server), inputs)
      end
      assert_equal 1, File.readlines(log).size, "A case must not reach the server's tool"
    end
  end

  test "an evaluation passes a good answer and fails a bad one" do
    call = record_booking
    test_case = FlightRecorder::CaseExporter.call(call, name: "berlin", expected_output: EXPECTED)
    evaluation = Class.new(RubyLLM::Evaluation) do
      def self.name = "BookingAgentRegressionsEvaluation"
      dataset [ test_case ]
      evaluator false
      define_method(:perform) { |input| FlightRecorder::CaseRunner.call(BookingAgent.new, input) }
      define_method(:assertions) { assert_includes output, "booked" }
    end

    stub_replies tool_call(:booking, city: "Berlin"), "Table booked."
    assert evaluation.run.passed?

    stub_replies "I cannot help."
    assert_not evaluation.run.passed?
  end

  private

  def exported_inputs
    FlightRecorder::CaseExporter.call(record_booking, name: "berlin", expected_output: EXPECTED).fetch("inputs")
  end

  def in_dataset(text)
    Dir.mktmpdir do |directory|
      path = Pathname(directory).join("cases.yml")
      path.write(text)
      yield path
    end
  end
end
