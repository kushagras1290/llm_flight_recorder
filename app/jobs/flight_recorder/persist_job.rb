# frozen_string_literal: true

module FlightRecorder
  # Inserts one recorded Call or ToolRun.
  class PersistJob < ApplicationJob
    MAX_ATTEMPTS = 5
    MODELS = %w[FlightRecorder::Call FlightRecorder::ToolRun].freeze

    # Arguments hold prompts, which must stay out of the log.
    self.log_arguments = false

    # Enqueued at once even inside a host transaction. A deferred enqueue would
    # run after the subscriber's rescue, where a failure reaches the host app.
    self.enqueue_after_transaction_commit = false

    retry_on ActiveRecord::ActiveRecordError, wait: :polynomially_longer, attempts: MAX_ATTEMPTS

    def perform(model_name, attributes)
      raise ArgumentError, "Unknown record type: #{model_name}" unless MODELS.include?(model_name)

      model = model_name.constantize
      model.transaction(requires_new: true) { model.create!(attributes) }
    rescue ActiveRecord::RecordNotUnique
      # The job ran twice, and the first run saved the row.
      nil
    end
  end
end
