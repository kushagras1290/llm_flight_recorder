# frozen_string_literal: true

require "test_helper"

# A failure of the recorder must never change what the host app gets.
class FailureTest < ActiveSupport::TestCase
  test "a raising redactor does not change the answer" do
    FlightRecorder.config.redactor = ->(_text) { raise "Broken redactor" }
    assert_answer_survives(RuntimeError)
  end

  test "a redactor that returns nil does not change the answer" do
    FlightRecorder.config.redactor = ->(_text) { }
    assert_answer_survives(FlightRecorder::RedactorError)
  end

  test "an unimplemented or endless redactor does not change the answer" do
    FlightRecorder.config.redactor = ->(_text) { raise NotImplementedError, "Later" }
    assert_answer_survives(NotImplementedError)

    endless = ->(text) { endless.call(text) }
    FlightRecorder.config.redactor = endless
    assert_answer_survives(SystemStackError)
  end

  test "a queue that is down does not change the answer" do
    with_adapter(FlightRecorder::PersistJob, DownAdapter.new) { assert_answer_survives(IOError) }
  end

  test "a queue that refuses the job is reported" do
    with_adapter(FlightRecorder::PersistJob, RefusingAdapter.new) { assert_answer_survives(ActiveJob::EnqueueError) }
  end

  test "the host transaction does not delay the job" do
    stub_replies "Hi"
    ActiveRecord::Base.transaction do
      assert_enqueued_jobs(1) { RubyLLM.chat(model: MODEL).ask("Hi") }
    end
  end

  test "an LLM error still reaches the app and is recorded" do
    stub_replies RubyLLM::RateLimitError.new("Slow down")
    assert_raises(RubyLLM::RateLimitError) { RubyLLM.chat(model: MODEL).ask("Hi") }
    perform_enqueued_jobs

    call = FlightRecorder::Call.sole
    assert_equal [ "RubyLLM::RateLimitError", "Slow down", nil ], [ call.error_class, call.error_message, call.response ]
  end

  private

  def assert_answer_survives(error_class)
    stub_replies "The answer"
    reports = capture_error_reports(error_class) do
      assert_equal "The answer", RubyLLM.chat(model: MODEL).ask("Hi").content
    end
    assert_equal [ [ true, "flight_recorder" ] ], reports.map { |report| [ report.handled?, report.source ] }
    assert_equal 0, FlightRecorder::Call.count
  end
end
