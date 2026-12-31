# frozen_string_literal: true

module FlightRecorder
  # Names the trace an event belongs to.
  module TraceIdentity
    IVAR = :@flight_recorder_trace
    LOCK = Mutex.new
    private_constant :IVAR, :LOCK

    module_function

    # First match wins: the workflow, the persisted chat, then an ID kept on
    # the chat object.
    def for(payload)
      if payload[:workflow_id]
        "workflow:#{Sanitizer.clean(payload[:workflow_id])}"
      elsif (id = chat_id(payload))
        "chat:#{Sanitizer.clean(id)}"
      else
        "run:#{run_id(payload.fetch(:chat))}"
      end
    end

    # RubyLLM 2.3 puts +chat_id+ on +agent.ruby_llm+ only, so for an
    # +acts_as_chat+ record it is read from the run that links the chat to it.
    def chat_id(payload)
      return payload[:chat_id] if payload[:chat_id]

      run = payload[:chat].instance_variable_get(:@run)
      run.chat_id if run.respond_to?(:chat_id)
    end

    # The owner's object_id is stored too, because Chat#dup copies instance
    # variables and a branched conversation is a trace of its own.
    def run_id(chat)
      LOCK.synchronize do
        owner, id = chat.instance_variable_get(IVAR)
        next id if owner == chat.object_id

        SecureRandom.uuid.tap { |uuid| chat.instance_variable_set(IVAR, [ chat.object_id, uuid ]) }
      end
    end
    private_class_method :chat_id, :run_id
  end
end
