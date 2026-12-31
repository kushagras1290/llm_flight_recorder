# frozen_string_literal: true

FlightRecorder.configure do |config|
  # Who may open the dashboard. It shows customer conversations, so it answers
  # 403 until this returns a truthy value. Return the user, not true, and the
  # replay rate limit counts per user. This example fits Devise and an admin?
  # method on the user:
  #
  # config.authenticate = lambda do |request|
  #   user = request.env["warden"]&.user
  #   user if user&.admin?
  # end

  # Models a recorded call may be replayed on. Empty turns replay off.
  # config.replay_models = ["gpt-5.5", "gpt-5.4-mini"]

  # Hash keys whose values are masked before anything is stored. Matches part of
  # a key.
  # config.redact_keys += ["address"]

  # Masks personal data in free text, which key matching cannot find.
  # config.redactor = ->(text) { text.gsub(/\b\d{10}\b/, "[PHONE]") }

  # Age at which FlightRecorder::PruneJob deletes a recording.
  config.retention = 30.days

  # Share of traces to keep, from 0 to 1.
  # config.sample_rate = 1.0
end
