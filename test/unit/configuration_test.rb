# frozen_string_literal: true

require "test_helper"

class ConfigurationTest < ActiveSupport::TestCase
  INVALID = {
    enabled: "yes", sample_rate: 1.5, max_content_bytes: 0, redact_keys: [ "--" ], redactor: "x", queue_name: nil,
    retention: 30, authenticate: true, replay_models: [ nil ], replay_max_rounds: "3", replays_per_minute: 0
  }.freeze

  test "the defaults are valid and safe" do
    config = FlightRecorder::Configuration.new.validate!
    assert_nil config.authenticate
    assert_empty config.replay_models
    assert_equal 30.days, config.retention
  end

  INVALID.each do |name, value|
    test "rejects a wrong #{name}" do
      config = FlightRecorder::Configuration.new
      config.public_send(:"#{name}=", value)
      error = assert_raises(FlightRecorder::ConfigurationError) { config.validate! }
      assert_includes error.message, "config.#{name}"
    end
  end

  test "checks every setting" do
    settings = FlightRecorder::Configuration.new.instance_variables.map { |name| name.to_s.delete("@").to_sym }
    assert_equal settings.sort, INVALID.keys.sort
  end
end
