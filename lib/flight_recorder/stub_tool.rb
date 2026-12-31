# frozen_string_literal: true

module FlightRecorder
  # Stands in for a real tool: the model sees the same name, description and
  # schema, and every call is answered from the tape.
  class StubTool < RubyLLM::Tool
    DIVERGED = "Replay stopped: this tool call was not recorded."

    attr_reader :name, :namespace, :description, :parameters_schema

    def initialize(tape:, name:, description:, parameters_schema:, namespace: nil)
      super()
      @tape = tape
      @name = name
      @namespace = namespace
      @description = description
      @parameters_schema = parameters_schema
    end

    def execute(**arguments)
      result = @tape.play(qualified_name, arguments)
      result.nil? ? halt(DIVERGED) : result
    end
  end
end
