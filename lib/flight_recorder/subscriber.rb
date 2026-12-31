# frozen_string_literal: true

module FlightRecorder
  # Listens to RubyLLM's events and enqueues what they recorded. Nothing here
  # may reach the host app: a lost recording is better than a failed answer.
  class Subscriber
    SAMPLE_BUCKETS = 2**32

    # SystemStackError and ScriptError are not StandardErrors, but a cyclic
    # tool argument or an unimplemented redactor can raise them.
    CAPTURE_ERRORS = [ StandardError, SystemStackError, ScriptError ].freeze

    class << self
      def install
        return if @subscriptions

        subscriber = new
        @subscriptions = [
          subscribe("chat.ruby_llm") { |*event| subscriber.chat(*event) },
          subscribe("tool_call.ruby_llm") { |*event| subscriber.tool_call(*event) }
        ]
      end

      def uninstall
        @subscriptions&.each { |subscription| ActiveSupport::Notifications.unsubscribe(subscription) }
        @subscriptions = nil
      end

      private

      def subscribe(name)
        ActiveSupport::Notifications.subscribe(name) do |_name, started_at, finished_at, _id, payload|
          yield payload, started_at, finished_at
        end
      end
    end

    def chat(payload, started_at, finished_at)
      capture(payload, Call) { Snapshot.call(payload, started_at:, finished_at:) }
    end

    def tool_call(payload, started_at, finished_at)
      return if paused?(payload)

      capture(payload, ToolRun) { Snapshot.tool_run(payload, started_at:, finished_at:) }
    end

    private

    def capture(payload, model)
      return unless FlightRecorder.config.enabled
      return if OWN_WORKFLOWS.include?(payload[:workflow_name])
      return unless sampled?(TraceIdentity.for(payload))

      PersistJob.perform_later(model.name, yield) do |job|
        raise job.enqueue_error if job.enqueue_error
      end
    rescue *CAPTURE_ERRORS => error
      Rails.error.report(error, handled: true, severity: :warning, source: "flight_recorder")
    end

    # Decided per trace, so a trace is never half recorded.
    def sampled?(trace_uid)
      Zlib.crc32(trace_uid) < FlightRecorder.config.sample_rate * SAMPLE_BUCKETS
    end

    # A tool that waits for a person or a task has no result yet. RubyLLM marks
    # that with a bare Object, and sends another event once the tool finishes.
    def paused?(payload)
      payload[:result].instance_of?(Object)
    end
  end
end
