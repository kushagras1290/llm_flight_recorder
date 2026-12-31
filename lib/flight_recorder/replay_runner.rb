# frozen_string_literal: true

module FlightRecorder
  # Continues a conversation from one recorded call on another model, with every
  # tool answered from the tape, and saves the outcome on the Replay.
  class ReplayRunner
    USAGE_EVENT = "usage.ruby_llm"

    def self.call(replay)
      new(replay).call
    end

    def initialize(replay)
      @replay = replay
      @recorded_call = replay.call
      @usage = []
    end

    # Returns the replay. A replay that already started is left alone, so a job
    # delivered twice does not pay for the model twice.
    def call
      return @replay unless @replay.claim

      started = monotonic_ms
      outcome = run
      @replay.update!(**outcome, **usage_totals, duration_ms: monotonic_ms - started)
      @replay
    end

    private

    def run
      raise NonReplayableError, @recorded_call.replay_blocker if @recorded_call.replay_blocker

      response = collect_usage { tape_chat.complete(workflow: REPLAY_WORKFLOW, id: @replay.uid) }
      { status: "succeeded", output: Sanitizer.new.call(response.content.to_s) }
    rescue DivergenceError => error
      { status: "diverged", divergence: error.divergence }
    rescue StandardError => error
      { status: "failed", error_class: error.class.name, error_message: Sanitizer.new.call(error.message) }
    end

    def tape_chat
      tape = Tape.new(@recorded_call.tape_runs)
      chat = RubyLLM.chat(model: @replay.model, provider: @replay.provider.presence)
      chat.with_temperature(@recorded_call.temperature) if @recorded_call.temperature
      chat.with_schema(@recorded_call.schema) if @recorded_call.schema
      chat.with_tool_options(rounds: FlightRecorder.config.replay_max_rounds)
      TapeChat.new(chat, tape).install(stubs(tape)).add_messages(@recorded_call.input_messages)
    end

    def stubs(tape)
      @recorded_call.tool_definitions.map do |definition|
        StubTool.new(tape:, name: definition["name"], description: definition["description"],
                     parameters_schema: definition["parameters"])
      end
    end

    # Subscriptions are process-wide, so events of other threads are filtered
    # out by the workflow ID, which is the replay's own.
    def collect_usage(&)
      collect = lambda do |_name, _started, _finished, _id, payload|
        @usage << payload if payload[:workflow_id] == @replay.uid
      end
      ActiveSupport::Notifications.subscribed(collect, USAGE_EVENT, &)
    end

    # One unknown amount makes the whole sum unknown, never smaller.
    def usage_totals
      costs = @usage.map { |payload| payload[:cost]&.total }
      {
        input_tokens: total(@usage.map { |payload| payload[:tokens]&.input }),
        output_tokens: total(@usage.map { |payload| payload[:tokens]&.output }),
        cost: total(costs.map { |cost| cost && BigDecimal(cost.to_s) })
      }
    end

    def total(values)
      values.sum if values.any? && values.none?(&:nil?)
    end

    def monotonic_ms
      Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
    end
  end
end
