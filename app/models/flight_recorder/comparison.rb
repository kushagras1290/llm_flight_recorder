# frozen_string_literal: true

module FlightRecorder
  # Sets a replay beside the recorded calls it covers: all calls from the same
  # point until the model answered. Tool time is left out, because stubs return
  # at once.
  class Comparison
    Side = Data.define(:model, :output, :input_tokens, :output_tokens, :cost, :duration_ms, :calls_count)

    attr_reader :replay

    def initialize(replay)
      @replay = replay
    end

    def recorded
      @recorded ||= Side.new(
        model: calls.map(&:model).uniq.to_sentence, output: calls.last.output,
        input_tokens: total(:input_tokens), output_tokens: total(:output_tokens), cost: total(:cost),
        duration_ms: total(:duration_ms), calls_count: calls.size
      )
    end

    def replayed
      Side.new(model: replay.model, output: replay.output, input_tokens: replay.input_tokens,
               output_tokens: replay.output_tokens, cost: replay.cost, duration_ms: replay.duration_ms,
               calls_count: nil)
    end

    private

    def calls
      @calls ||= replay.call.turn_calls
    end

    # An unknown amount makes the sum unknown, except for a failed call, whose
    # usage nobody reported.
    def total(attribute)
      values = calls.reject(&:failed?).map(&attribute)
      values.sum if values.any? && values.none?(&:nil?)
    end
  end
end
