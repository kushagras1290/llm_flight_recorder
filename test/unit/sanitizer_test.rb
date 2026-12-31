# frozen_string_literal: true

require "test_helper"

class SanitizerTest < ActiveSupport::TestCase
  def sanitize(value) = FlightRecorder::Sanitizer.new.call(value)

  test "masks matching keys at any depth and in any spelling" do
    value = { "user" => [ { "apiKey" => "a", "API-Key" => 1, "x_authorization_header" => nil, "name" => "Ann" } ] }
    masked = { "user" => [ { "apiKey" => "[REDACTED]", "API-Key" => "[REDACTED]",
                             "x_authorization_header" => "[REDACTED]", "name" => "Ann" } ] }
    assert_equal masked, sanitize(value)
  end

  test "masks keys inside JSON strings, also nested ones" do
    inner = JSON.generate({ token: "t0p" })
    assert_equal({ "body" => JSON.generate({ token: "[REDACTED]" }) }, JSON.parse(sanitize(JSON.generate({ body: inner }))))
  end

  test "keeps the bytes of a JSON string that holds nothing sensitive" do
    text = %( { "a":  1.50, "b": [ ] } )
    assert_equal text, sanitize(text)
  end

  test "an invalid byte cannot hide a secret from the JSON parser" do
    assert_not_includes sanitize("{\"password\": \"hunter2\", \"x\": \"\xFF\0\"}"), "hunter2"
  end

  test "hides JSON that is nested too deeply to inspect" do
    sanitizer = FlightRecorder::Sanitizer.new
    assert_equal "[REDACTED]", sanitizer.call("[" * 200 + "\"secret\"" + "]" * 200)
    assert sanitizer.incomplete?
  end

  test "redacts before it truncates" do
    FlightRecorder.config.max_content_bytes = 12
    FlightRecorder.config.redactor = ->(text) { text.gsub(/\d{10}/, "[P]") }
    assert_equal "call [P] now", sanitize("call 5551234567 now")
  end

  test "handles binary and foreign encodings" do
    assert_equal "caf\u00e9", sanitize("caf\u00e9".b)
    assert_equal "caf\u00e9", sanitize("caf\u00e9".encode("ISO-8859-1"))
  end

  test "does not change its input" do
    value = { "password" => "x".dup, "list" => [ "a".dup ] }
    copy = Marshal.load(Marshal.dump(value))
    FlightRecorder.config.redactor = ->(text) { text << "!" }
    sanitize(value)
    assert_equal copy, value
  end
end
