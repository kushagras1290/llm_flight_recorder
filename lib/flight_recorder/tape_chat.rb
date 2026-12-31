# frozen_string_literal: true

module FlightRecorder
  # Runs a chat whose tools are answered from a tape. Shared by replays and
  # regression cases, so both have the same guarantee: no real tool runs.
  class TapeChat
    def initialize(chat, tape)
      @chat = chat
      @tape = tape
    end

    # Replaces the chat's tools with +stubs+ and closes its MCP connections.
    # What is left, such as code execution, is intercepted before it runs.
    def install(stubs)
      @chat.with_tools(nil).with_mcp(nil).with_provider_tools(nil).with_tools(*stubs)
      stubbed = stubs.map(&:qualified_name)
      @chat.around_tool_call do |tool_call, &run|
        name = tool_call.qualified_name
        next run.call if stubbed.include?(name)

        @tape.play(name, tool_call.arguments) || raise(DivergenceError, @tape.divergence)
      end
      self
    end

    def add_messages(messages)
      messages.each { |message| @chat.add_message(message_options(message)) }
      self
    end

    # Runs the conversation until the model answers. Raises DivergenceError when
    # it asked for something the tape does not hold.
    def complete(workflow:, id:)
      RubyLLM.workflow(workflow, id:) { @chat.complete }.tap do
        raise DivergenceError, @tape.divergence if @tape.divergence
      end
    end

    private

    def message_options(message)
      tool_calls = message["tool_calls"]&.map do |tool_call|
        RubyLLM::ToolCall.new(id: tool_call["id"], name: tool_call["name"], arguments: tool_call["arguments"])
      end
      { role: message["role"].to_sym, content: message["content"], tool_calls:,
        tool_call_id: message["tool_call_id"] }.compact
    end
  end
end
