# frozen_string_literal: true

require "test_helper"

class JobsTest < ActiveSupport::TestCase
  test "a persist job that runs twice inserts one row" do
    stub_replies "Hi"
    RubyLLM.chat(model: MODEL).ask("Hi")
    2.times { perform_enqueued_jobs_again }

    assert_equal 1, FlightRecorder::Call.count
  end

  test "a persist job gives up after five attempts" do
    attributes = { "uid" => "x" }
    attempts = 0
    reject = lambda do |*|
      attempts += 1
      raise ActiveRecord::ConnectionNotEstablished, "Down"
    end
    FlightRecorder::Call.define_singleton_method(:create!, reject)
    error = assert_raises(Minitest::UnexpectedError) do
      perform_enqueued_jobs { FlightRecorder::PersistJob.perform_later("FlightRecorder::Call", attributes) }
    end
    assert_kind_of ActiveRecord::ConnectionNotEstablished, error.error
    assert_equal 5, attempts
  ensure
    FlightRecorder::Call.singleton_class.remove_method(:create!)
  end

  test "a persist job only creates this gem's records" do
    assert_raises(ArgumentError) { FlightRecorder::PersistJob.perform_now("Chat", {}) }
  end

  test "jobs use the configured queue" do
    FlightRecorder.config.queue_name = :flight
    stub_replies "Hi"
    assert_enqueued_with(job: FlightRecorder::PersistJob, queue: "flight") { RubyLLM.chat(model: MODEL).ask("Hi") }
  end

  test "prune deletes old records and their replays, and keeps recent ones" do
    old = travel_to(31.days.ago) { record_booking }
    old.replays.create!(uid: "recent-replay", model: OTHER_MODEL)
    recent = travel_to(29.days.ago) { record_booking && FlightRecorder::Call.oldest_first.last }
    kept = recent.replays.create!(uid: "kept", model: OTHER_MODEL)
    assert_equal [ 4, 2, 2 ], counts

    FlightRecorder::PruneJob.perform_now

    assert_equal [ 2, 1, 1 ], counts
    assert_equal [ kept ], FlightRecorder::Replay.all.to_a
  end

  private

  def counts
    [ FlightRecorder::Call.count, FlightRecorder::ToolRun.count, FlightRecorder::Replay.count ]
  end

  def perform_enqueued_jobs_again
    enqueued_jobs.each { |job| ActiveJob::Base.execute(job.slice(*job.keys.grep(String))) }
  end
end
