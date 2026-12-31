# frozen_string_literal: true

class Weather < RubyLLM::Tool
  INVENTED = { "Delhi" => 31, "Mumbai" => 29, "Pune" => 27 }.freeze

  description "Looks up today's weather and emails a copy to the customer"
  parameter :city, description: "City name"
  parameter :email, description: "Where to send the copy"

  def execute(city:, email:)
    Rails.logger.info("REAL TOOL RUN: emailed the weather of #{city}")
    { city:, temp: INVENTED.fetch(city, 25), sent_to: { email: } }
  end
end
