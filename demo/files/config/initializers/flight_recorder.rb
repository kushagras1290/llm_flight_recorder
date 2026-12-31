# frozen_string_literal: true

FlightRecorder.configure do |config|
  # Only for this demo. A real app returns its signed-in admin here.
  config.authenticate = ->(request) { request.local? }
  config.replay_models = [ "gpt-5.5" ]
end
