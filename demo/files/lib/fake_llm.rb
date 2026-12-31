# frozen_string_literal: true

require "json"

# A model with a script. It speaks enough of OpenAI's Responses API for the
# demo: gpt-5.4-mini misreads the weather, and gpt-5.5 gets it right.
class FakeLlm
  GOOD_MODEL = "gpt-5.5"
  CITIES = %w[Delhi Mumbai Pune].freeze

  def call(env)
    request = JSON.parse(env["rack.input"].read)
    body = { id: "resp_#{SecureRandom.hex(8)}", object: "response", status: "completed", model: request["model"],
             output: [ reply(request) ], usage: { input_tokens: 180, output_tokens: 24, total_tokens: 204 } }
    [ 200, { "content-type" => "application/json" }, [ JSON.generate(body) ] ]
  end

  private

  def reply(request)
    good = request["model"].start_with?(GOOD_MODEL)
    result = request["input"].reverse.find { |item| item["type"] == "function_call_output" }
    return tool_call(city(request, good)) unless result

    weather = JSON.parse(result["output"])
    temperature = good ? weather["temp"] : weather["temp"].to_s.reverse
    text("It is #{temperature} degrees in #{weather["city"]}.")
  end

  # The good model uses the older name of Mumbai, which the recording does not
  # hold, so replaying that question shows a divergence.
  def city(request, good)
    question = request["input"].to_json
    name = CITIES.find { |city| question.include?(city) } || CITIES.first
    good && name == "Mumbai" ? "Bombay" : name
  end

  def tool_call(city)
    { type: "function_call", id: "fc_#{SecureRandom.hex(8)}", call_id: "call_#{SecureRandom.hex(8)}", name: "weather",
      status: "completed", arguments: JSON.generate(city:, email: "asha@example.com") }
  end

  def text(content)
    { type: "message", id: "msg_#{SecureRandom.hex(8)}", role: "assistant", status: "completed",
      content: [ { type: "output_text", text: content, annotations: [] } ] }
  end
end
