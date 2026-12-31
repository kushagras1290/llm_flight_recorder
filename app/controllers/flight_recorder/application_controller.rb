# frozen_string_literal: true

module FlightRecorder
  class ApplicationController < ActionController::Base
    CONTENT_SECURITY_POLICY = [
      "default-src 'none'", "script-src 'self'", "style-src 'self' 'nonce-%<nonce>s'", "img-src 'self' data:", "connect-src 'self'",
      "form-action 'self'", "base-uri 'none'", "frame-ancestors 'none'"
    ].join("; ").freeze
    SETUP_HINT = "Set config.authenticate in config/initializers/flight_recorder.rb to open this dashboard."

    before_action :set_security_headers
    before_action :require_access
    protect_from_forgery with: :exception

    layout "flight_recorder/application"
    helper_method :style_nonce

    private

    # Replaces the host app's policy, which may be looser.
    def set_security_headers
      response.headers["Content-Security-Policy"] = format(CONTENT_SECURITY_POLICY, nonce: style_nonce)
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["X-Frame-Options"] = "DENY"
      # Not "no-referrer": browsers would then post with a null origin, which
      # Rails' CSRF protection refuses.
      response.headers["Referrer-Policy"] = "same-origin"
      response.headers["Cache-Control"] = "no-store"
    end

    # Allows the one style element Turbo adds, for its progress bar.
    def style_nonce
      @style_nonce ||= SecureRandom.base64(16)
    end

    def require_access
      authenticate = FlightRecorder.config.authenticate
      @viewer = authenticate&.call(request)
      return if @viewer
      return render plain: SETUP_HINT, status: :forbidden if authenticate.nil? && Rails.env.local?

      head :forbidden
    rescue StandardError => error
      Rails.error.report(error, handled: true, source: "flight_recorder")
      head :forbidden
    end

    # Values that would raise later are ignored: ?model[]=x is not text, and
    # databases refuse a null byte.
    def text_param(name)
      value = params[name]
      value if value.is_a?(String) && !value.include?("\0")
    end
  end
end
