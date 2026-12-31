# frozen_string_literal: true

require "test_helper"

class PrivacyTest < ActiveSupport::TestCase
  SECRET = "s3cr3t-value"

  test "a secret never reaches the queue or the database" do
    Booking.result = { status: "ok", nested: [ { "apiKey" => SECRET } ], note: "table 4" }.to_json
    stub_replies tool_call(:booking, city: "Berlin", email: SECRET), "Booked."

    queued = queued_json { booking_chat.ask("Book") }
    perform_enqueued_jobs

    assert_equal 2, FlightRecorder::Call.count
    assert_equal({ "city" => "Berlin", "email" => "[REDACTED]" }, FlightRecorder::ToolRun.sole.arguments)
    assert_includes FlightRecorder::ToolRun.sole.result, "table 4"
    history = FlightRecorder::Call.oldest_first.last.input_messages
    assert_equal %w[user assistant tool], history.pluck("role")
    assert_not_includes queued, SECRET
    assert_not_includes database_text, SECRET
  end

  test "the redactor covers free text, keys, numbers and errors" do
    FlightRecorder.config.redactor = ->(text) { text.gsub("5551234567", "[PHONE]") }
    Booking.error = ArgumentError.new("No reply from 5551234567")
    stub_replies tool_call(:booking, city: { "5551234567" => 5_551_234_567 }), "Sorry"

    queued = queued_json { assert_raises(ArgumentError) { booking_chat.ask("Call 5551234567") } }
    perform_enqueued_jobs

    assert_not_includes queued, "5551234567"
    assert_not_includes database_text, "5551234567"
    assert_equal({ "city" => { "[PHONE]" => "[PHONE]" } }, FlightRecorder::ToolRun.sole.arguments)
  end

  test "a tool with a parameter named email keeps its schema" do
    record_booking

    definition = first_call.tool_definitions.sole
    assert_equal %w[city email], definition.dig("parameters", "properties").keys.sort
    assert_equal "string", definition.dig("parameters", "properties", "email", "type")
    assert_not_includes definition.to_json, "[REDACTED]"
  end

  test "job arguments stay out of the log" do
    assert_not FlightRecorder::PersistJob.log_arguments
  end
end
