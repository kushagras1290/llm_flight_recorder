# frozen_string_literal: true

module FlightRecorder
  # Serves the dashboard's own files, so it works with any asset setup.
  class AssetsController < ApplicationController
    OWN_FILES = Engine.root.join("app/assets/flight_recorder")
    FILES = {
      "flight_recorder.css" => [ OWN_FILES.join("flight_recorder.css"), "text/css" ],
      "flight_recorder.js" => [ OWN_FILES.join("flight_recorder.js"), "text/javascript" ],
      "turbo.js" => [ Turbo::Engine.root.join("app/assets/javascripts/turbo.min.js"), "text/javascript" ]
    }.freeze

    # Rails refuses to serve scripts to <script> tags because they could hold
    # private data. These files are public code.
    skip_after_action :verify_same_origin_request

    def show
      path, type = FILES.fetch(text_param(:name)) { raise ActiveRecord::RecordNotFound }
      response.headers["Cache-Control"] = "private, max-age=#{1.day.to_i}"
      render body: path.read, content_type: type
    end
  end
end
