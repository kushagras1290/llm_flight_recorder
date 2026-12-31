# frozen_string_literal: true

module FlightRecorder
  class ApplicationJob < ActiveJob::Base
    queue_as { FlightRecorder.config.queue_name }
  end
end
