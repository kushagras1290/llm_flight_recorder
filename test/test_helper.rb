# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "bundler/setup"
require_relative "dummy/config/environment"
require "rails/test_help"
require "ruby_llm/test_helper"
require "webmock/minitest"
require_relative "support/database"
require_relative "support/fakes"

TestDatabase.prepare

class ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include RubyLLM::TestHelper

  MODEL = "gpt-5.4-mini"
  OTHER_MODEL = "gpt-5.5"

  setup do
    FlightRecorder.reset_config!
    FlightRecorder::RateLimitStore.clear
    Booking.reset
    prevent_stray_requests
  end

  # Runs the block, then the jobs it enqueued, and returns the block's value.
  def record(&)
    yield.tap { perform_enqueued_jobs }
  end

  # Records one question that a tool call and an answer follow.
  def record_booking(arguments: { city: "Berlin" }, answer: "Booked.", chat: booking_chat)
    stub_replies(tool_call(:booking, **arguments), answer, cost: 0.01)
    record { chat.ask("Book a table") }
    first_call
  end

  def booking_chat
    RubyLLM.chat(model: MODEL).with_tools(Booking)
  end

  def first_call
    FlightRecorder::Call.oldest_first.first
  end

  def run_replay(call, model: OTHER_MODEL)
    replay = call.replays.create!(uid: SecureRandom.uuid, model:)
    FlightRecorder::ReplayRunner.call(replay)
  end

  def with_adapter(job_class, adapter)
    original = job_class._test_adapter
    job_class.enable_test_adapter(adapter)
    yield
  ensure
    job_class.enable_test_adapter(original)
  end

  # Everything the block wrote to the queue, as the JSON a queue would hold.
  def queued_json(&)
    JSON.generate(capture_jobs(&).map { |job| job["arguments"] || job[:args] })
  end

  def capture_jobs
    before = enqueued_jobs.size
    yield
    enqueued_jobs.drop(before)
  end

  # Every stored value of every table of this gem.
  def database_text
    [ FlightRecorder::Call, FlightRecorder::ToolRun, FlightRecorder::Replay ]
      .flat_map { |model| model.all.map(&:attributes) }.to_json
  end
end
