# frozen_string_literal: true

module FlightRecorder
  class Engine < ::Rails::Engine
    isolate_namespace FlightRecorder

    initializer "flight_recorder.subscribe", after: "ruby_llm.instrumentation" do
      Subscriber.install
    end

    config.after_initialize do
      FlightRecorder.config.validate!
    end
  end
end
