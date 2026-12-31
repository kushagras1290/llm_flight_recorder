# frozen_string_literal: true

module FlightRecorder
  # Converts a RubyLLM event payload to sanitized attributes made of plain JSON
  # types, ready to be job arguments.
  #
  # Identifiers, tool names and schemas are stored as they are: they link rows
  # together or are code. Everything a person or a model wrote is sanitized.
  class Snapshot
    TIME_PRECISION = 6

    def self.call(payload, started_at:, finished_at:)
      new(payload, started_at:, finished_at:).call_attributes
    end

    def self.tool_run(payload, started_at:, finished_at:)
      new(payload, started_at:, finished_at:).tool_run_attributes
    end

    # Returns +value+ built only from types JSON has.
    def self.plain(value)
      case value
      when nil, true, false, String, Integer then value
      when Float then value.finite? ? value : value.to_s
      when Hash then value.to_h { |key, item| [ key.to_s, plain(item) ] }
      when Array then value.map { |item| plain(item) }
      else value.to_s
      end
    end

    # The arguments a tool call is stored and matched by.
    def self.arguments(value, sanitizer)
      sanitizer.call(plain(value || {}))
    end

    def initialize(payload, started_at:, finished_at:)
      @payload = payload
      @started_at = started_at
      @finished_at = finished_at
      @sanitizer = Sanitizer.new
    end

    def call_attributes
      messages = @payload.fetch(:input_messages)
      response = @payload[:response]
      attributes = shared_attributes.merge(
        "provider" => @payload.fetch(:provider).to_s,
        "model" => @payload.fetch(:model).to_s,
        "streaming" => @payload[:streaming] ? true : false,
        "temperature" => @payload[:temperature]&.to_f,
        "schema" => self.class.plain(@payload[:schema]),
        "input_messages" => messages.map { |message| message_attributes(message) },
        "response" => response && message_attributes(response),
        "tool_definitions" => tool_definitions,
        "tool_call_ids" => response ? response.tool_calls.map(&:id) : [],
        "input_tokens" => response&.tokens&.input,
        "output_tokens" => response&.tokens&.output,
        "cost" => decimal(response && @payload[:cost]&.total)
      )
      attributes["replayable"] = !@sanitizer.incomplete? && messages.all? { |message| message.attachments.empty? }
      attributes
    end

    def tool_run_attributes
      content, complete = tool_result
      attributes = shared_attributes.merge(
        "tool_call_id" => @payload.fetch(:tool_call_id).to_s,
        "name" => (@payload[:tool]&.qualified_name || @payload.fetch(:tool_name)).to_s,
        "arguments" => self.class.arguments(@payload[:tool_arguments], @sanitizer),
        "result" => content && @sanitizer.call(content)
      )
      attributes["replayable"] = complete && !@sanitizer.incomplete?
      attributes
    end

    private

    def shared_attributes
      error = @payload[:exception_object]
      {
        "uid" => SecureRandom.uuid,
        "trace_uid" => TraceIdentity.for(@payload),
        "agent_name" => @payload[:agent_name],
        "duration_ms" => [ ((@finished_at - @started_at) * 1000).round, 0 ].max,
        "error_class" => error&.class&.name,
        "error_message" => error && @sanitizer.call(error.message),
        "started_at" => @started_at.utc.iso8601(TIME_PRECISION)
      }
    end

    def message_attributes(message)
      {
        "role" => message.role.to_s,
        "content" => message.content && @sanitizer.call(message.content),
        "tool_calls" => message.tool_calls.map { |tool_call| tool_call_attributes(tool_call) }.presence,
        "tool_call_id" => message.tool_call_id,
        "attachments" => message.attachments.size.nonzero?,
        "finish_reason" => message.finish_reason&.to_s
      }.compact
    end

    def tool_call_attributes(tool_call)
      {
        "id" => tool_call.id,
        "name" => tool_call.qualified_name.to_s,
        "arguments" => self.class.arguments(tool_call.arguments, @sanitizer)
      }
    end

    def tool_definitions
      @payload.fetch(:chat).tools.values.map do |tool|
        {
          "name" => tool.qualified_name.to_s,
          "description" => tool.description,
          "parameters" => self.class.plain(tool.parameters_schema)
        }
      end
    end

    # The text the model received, and whether that text is all it received.
    # The final result of a background tool arrives in a later message, so its
    # first result alone cannot be replayed.
    def tool_result
      return [ nil, false ] if @payload[:exception_object]

      result = @payload[:result]
      background = result.is_a?(RubyLLM::Tool::BackgroundResult)
      result = result.content if background || result.is_a?(RubyLLM::Tool::Halt)
      content, attachments = RubyLLM::Tool.split_result(result)
      [ content, attachments.empty? && !background ]
    end

    def decimal(amount)
      BigDecimal(amount.to_s).to_s("F") if amount
    end
  end
end
