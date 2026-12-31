# frozen_string_literal: true

RubyLLM.configure do |config|
  config.openai_api_key = ENV.fetch("OPENAI_API_KEY", "demo")
  config.openai_api_base = "http://127.0.0.1:#{ENV.fetch("PORT", 3000)}/fake_llm/v1" unless ENV.key?("OPENAI_API_KEY")
end
