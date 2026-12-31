# frozen_string_literal: true

module FlightRecorder
  # Runs the current agent, with its current prompt, model and tool schemas,
  # against recorded tool results.
  class CaseRunner
    # +agent+ is a RubyLLM::Agent or RubyLLM::Chat without a conversation yet,
    # and +input+ the +inputs+ of an exported case. Returns +agent+, whose
    # transcript RubyLLM's evaluations read. Raises DivergenceError when it asks
    # for a tool call that was not recorded.
    def self.call(agent, input)
      input = input.deep_stringify_keys
      chat = agent.respond_to?(:chat) ? agent.chat : agent
      chat = chat.to_llm if chat.respond_to?(:to_llm)
      tape = Tape.new(input.fetch("tape"))

      TapeChat.new(chat, tape).install(stubs(chat, tape)).add_messages(input.fetch("messages"))
              .complete(workflow: CASE_WORKFLOW, id: SecureRandom.uuid)
      agent
    end

    def self.stubs(chat, tape)
      registered_tools(chat).map do |tool|
        StubTool.new(tape:, name: tool.name, namespace: tool.namespace, description: tool.description,
                     parameters_schema: tool.parameters_schema)
      end
    end
    private_class_method :stubs

    # The agent's own tools and those of its MCP servers. RubyLLM's built-in
    # tools, such as code execution, cannot be replaced, so TapeChat intercepts
    # them instead.
    def self.registered_tools(chat)
      tools = chat.tools
      bare = chat.dup.with_tools(nil).with_mcp(nil)
      tools.except(*bare.tools.keys).values
    end
    private_class_method :registered_tools
  end
end
