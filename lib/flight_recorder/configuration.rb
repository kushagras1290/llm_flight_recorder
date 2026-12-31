# frozen_string_literal: true

module FlightRecorder
  # Settings, with the defaults listed in the README.
  class Configuration
    DEFAULT_REDACT_KEYS = %w[password token secret api_key authorization email phone].freeze
    DEFAULT_MAX_CONTENT_BYTES = 65_536
    DEFAULT_REPLAY_MAX_ROUNDS = 10
    DEFAULT_REPLAYS_PER_MINUTE = 10

    attr_accessor :enabled, :sample_rate, :max_content_bytes, :redact_keys, :redactor, :queue_name, :retention,
                  :authenticate, :replay_models, :replay_max_rounds, :replays_per_minute

    def initialize
      @enabled = true
      @sample_rate = 1.0
      @max_content_bytes = DEFAULT_MAX_CONTENT_BYTES
      @redact_keys = DEFAULT_REDACT_KEYS.dup
      @redactor = nil
      @queue_name = :default
      @retention = 30.days
      @authenticate = nil
      @replay_models = []
      @replay_max_rounds = DEFAULT_REPLAY_MAX_ROUNDS
      @replays_per_minute = DEFAULT_REPLAYS_PER_MINUTE
    end

    # Called once the host app has booted, so a bad setting stops the boot
    # instead of silently losing recordings.
    def validate!
      check(:enabled, "true or false") { [ true, false ].include?(enabled) }
      check(:sample_rate, "a number from 0 to 1") { sample_rate.is_a?(Numeric) && sample_rate.between?(0, 1) }
      check(:max_content_bytes, "a positive Integer") { positive_integer?(max_content_bytes) }
      check(:redact_keys, "an Array of names with letters or digits") do
        redact_keys.is_a?(Array) && redact_keys.all? { |key| key.to_s.match?(/[[:alnum:]]/) }
      end
      check(:redactor, "nil or callable") { redactor.nil? || redactor.respond_to?(:call) }
      check(:queue_name, "present") { queue_name.present? }
      check(:retention, "a positive duration") { retention.is_a?(ActiveSupport::Duration) && retention.positive? }
      check(:authenticate, "nil or callable") { authenticate.nil? || authenticate.respond_to?(:call) }
      check(:replay_models, "an Array of model names") do
        replay_models.is_a?(Array) && replay_models.all? { |model| model.is_a?(String) && model.present? }
      end
      check(:replay_max_rounds, "a positive Integer") { positive_integer?(replay_max_rounds) }
      check(:replays_per_minute, "a positive Integer") { positive_integer?(replays_per_minute) }
      self
    end

    private

    def check(name, expected)
      return if yield

      raise ConfigurationError, "FlightRecorder.config.#{name} must be #{expected}, got #{public_send(name).inspect}"
    end

    def positive_integer?(value)
      value.is_a?(Integer) && value.positive?
    end
  end
end
