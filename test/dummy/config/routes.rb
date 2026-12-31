# frozen_string_literal: true

Rails.application.routes.draw do
  mount FlightRecorder::Engine, at: "/flight_recorder"
end
