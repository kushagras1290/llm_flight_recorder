# frozen_string_literal: true

module FlightRecorder
  class ReplaysController < ApplicationController
    RATE_WINDOW = 1.minute

    before_action :limit_rate, only: :create

    def show
      @replay = Replay.includes(:call).find_by!(uid: text_param(:uid))
      @comparison = Comparison.new(@replay)
    end

    def create
      @call = Call.find_by!(uid: text_param(:call_uid))
      model = text_param(:model)
      return refuse("Choose a model from the list.") unless FlightRecorder.config.replay_models.include?(model)
      return refuse(@call.replay_blocker) if @call.replay_blocker

      replay = @call.replays.create!(uid: SecureRandom.uuid, model:)
      enqueue(replay)
      redirect_to replay_path(replay), status: :see_other
    end

    private

    def refuse(reason)
      @alert = reason
      render "flight_recorder/calls/show", status: :unprocessable_content
    end

    # A replay that never reached the queue must not look like one that waits.
    def enqueue(replay)
      ReplayJob.perform_later(replay) { |job| raise job.enqueue_error if job.enqueue_error }
    rescue StandardError => error
      Rails.error.report(error, handled: true, source: "flight_recorder")
      replay.update!(status: "failed", error_class: error.class.name, error_message: "The replay could not be queued.")
    end

    def limit_rate
      key = "flight_recorder:replays:#{rate_limit_identity}"
      count = RateLimitStore.increment(key, expires_in: RATE_WINDOW)
      return if count <= FlightRecorder.config.replays_per_minute

      response.headers["Retry-After"] = RATE_WINDOW.to_i.to_s
      render plain: "Too many replays. Try again in a minute.", status: :too_many_requests
    end

    # The user when +authenticate+ returns one, or else the client's address.
    def rate_limit_identity
      return "#{@viewer.class.name}:#{@viewer.id}" if @viewer.respond_to?(:id) && @viewer.id

      "ip:#{request.remote_ip}"
    end
  end
end
