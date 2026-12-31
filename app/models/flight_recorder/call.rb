# frozen_string_literal: true

module FlightRecorder
  # One model request and its response.
  class Call < ApplicationRecord
    has_many :replays, dependent: :delete_all, inverse_of: :call

    scope :oldest_first, -> { order(:started_at, :id) }

    def to_param
      uid
    end

    def failed?
      error_class.present?
    end

    # The tool runs of the trace from this call onward, in recorded order.
    def tape_runs
      @tape_runs ||= ToolRun.where(trace_uid:, started_at: started_at..).oldest_first.to_a
    end

    # Why this call cannot be replayed or exported, or nil when it can.
    def replay_blocker
      return own_blocker unless replayable

      run = tape_runs.find { |tool_run| !tool_run.replayable }
      "The recorded result of the tool #{run.name} is incomplete: it failed, was cut, had an attachment, " \
        "or came from a background tool." if run
    end

    # This call and the ones that followed it until the model answered, linked
    # by the tool results each one received. A replay covers the same stretch.
    def turn_calls
      later = Call.where(trace_uid:, started_at: started_at..).where.not(id:).oldest_first.to_a
      calls = [ self ]
      while calls.last.tool_call_ids.any?
        following = later.find { |call| call.answers?(calls.last.tool_call_ids) }
        break unless following

        calls << later.delete(following)
      end
      calls
    end

    def answers?(ids)
      input_messages.any? { |message| ids.include?(message["tool_call_id"]) }
    end

    # The user message that started the turn, or nil for a later call of it.
    def prompt
      last = input_messages.last
      last["content"] if last && last["role"] == "user"
    end

    def output
      response&.fetch("content", nil)
    end

    private

    def own_blocker
      if input_messages.any? { |message| message["attachments"] }
        "This call has an attachment, which is not recorded."
      else
        "This call was longer than max_content_bytes, so its recording was cut."
      end
    end
  end
end
