# frozen_string_literal: true

module FlightRecorder
  # Base class for every error this gem raises.
  class Error < StandardError; end

  # A setting is missing or has the wrong type.
  class ConfigurationError < Error; end

  # The configured redactor returned something other than a String.
  class RedactorError < Error; end

  # The recording is incomplete, so replaying or exporting it would mislead.
  class NonReplayableError < Error; end

  # A regression case could not be built or written.
  class ExportError < Error; end

  # The model asked for a tool call the tape does not contain.
  class DivergenceError < Error
    attr_reader :divergence

    def initialize(divergence)
      @divergence = divergence
      super("The model asked for an unrecorded tool call: #{divergence["name"]} #{JSON.generate(divergence["arguments"])}")
    end
  end
end
