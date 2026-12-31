# frozen_string_literal: true

FlightRecorder::Engine.routes.draw do
  root to: "traces#index"

  # Host apps choose workflow IDs, so a trace ID may hold any character.
  resources :traces, only: %i[index show], param: :trace_uid, constraints: { trace_uid: /.+/ }, format: false
  resources :calls, only: :show, param: :uid do
    resources :replays, only: :create
    post :case, on: :member, to: "cases#create"
  end
  resources :replays, only: :show, param: :uid

  get "assets/:name", to: "assets#show", as: :dashboard_asset, constraints: { name: %r{[^/]+} }, format: false
end
