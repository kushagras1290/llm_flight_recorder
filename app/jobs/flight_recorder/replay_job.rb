# frozen_string_literal: true

module FlightRecorder
  # Runs one queued replay.
  class ReplayJob < ApplicationJob
    discard_on ActiveJob::DeserializationError

    def perform(replay)
      ReplayRunner.call(replay)
    end
  end
end
