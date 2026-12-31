# frozen_string_literal: true

class SupportAgent < RubyLLM::Agent
  model "gpt-5.4-mini"
  instructions "You answer weather questions. Always look the weather up."
  tools Weather
end
