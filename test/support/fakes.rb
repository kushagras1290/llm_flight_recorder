# frozen_string_literal: true

# A tool with a side effect that tests can count.
class Booking < RubyLLM::Tool
  description "Books a table"
  parameter :city, description: "The city"
  parameter :email, description: "Where to send the confirmation", required: false

  class << self
    attr_accessor :result, :error

    def runs
      @runs ||= Queue.new
    end

    def reset
      @runs = Queue.new
      @result = nil
      @error = nil
    end
  end

  def name = "booking"

  def execute(city:, email: nil)
    self.class.runs << { city:, email: }
    raise self.class.error if self.class.error

    self.class.result || "Booked in #{city}"
  end
end

class BookingAgent < RubyLLM::Agent
  model "gpt-5.4-mini"
  instructions "You book tables."
  tools Booking
end

class Message < ActiveRecord::Base
  acts_as_message
end

class Chat < ActiveRecord::Base
  acts_as_chat
end

# Speaks the Chat Completions protocol without a server, for replies that
# RubyLLM's own stubs cannot express, such as two tool calls at once.
module FakeCompletions
  BASE = "http://fake-llm.test/v1"

  def fake_chat
    RubyLLM.config.ollama_api_base = BASE
    RubyLLM.chat(model: "fake-model", provider: :ollama, assume_model_exists: true)
  end

  def stub_completions(*messages)
    RubyLLM::TestHelper::Script.clear
    responses = messages.map do |message|
      { status: 200, headers: { "Content-Type" => "application/json" }, body: JSON.generate(completion(message)) }
    end
    WebMock.stub_request(:post, "#{BASE}/chat/completions").to_return(*responses)
  end

  def tool_calls(*calls)
    { role: "assistant", content: nil, tool_calls: calls.map.with_index do |(name, arguments), index|
      { id: "call_#{index}", type: "function", function: { name:, arguments: JSON.generate(arguments) } }
    end }
  end

  private

  def completion(message)
    { id: "chatcmpl-1", object: "chat.completion", model: "fake-model",
      choices: [ { index: 0, finish_reason: message[:tool_calls] ? "tool_calls" : "stop", message: } ],
      usage: { prompt_tokens: 11, completion_tokens: 7, total_tokens: 18 } }
  end
end

# Queue adapters that lose jobs. They have names because Rails logs them.
class DownAdapter < ActiveJob::QueueAdapters::AbstractAdapter
  def enqueue(_job) = raise(IOError, "Queue is down")
end

class RefusingAdapter < ActiveJob::QueueAdapters::AbstractAdapter
  def enqueue(_job) = raise(ActiveJob::EnqueueError, "Refused")
end
