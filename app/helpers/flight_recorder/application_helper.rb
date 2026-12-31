# frozen_string_literal: true

module FlightRecorder
  module ApplicationHelper
    UNKNOWN = "unknown"
    SECOND_MS = 1_000
    SNIPPET_LENGTH = 140
    TIMELINE_WIDTH = 100.0
    MINIMUM_BAR = 0.8

    def versioned_asset(name)
      dashboard_asset_path(name, v: FlightRecorder::VERSION)
    end

    def cost_text(cost)
      cost.nil? ? UNKNOWN : "$#{number_with_precision(cost, precision: 6, strip_insignificant_zeros: true)}"
    end

    # A total that misses a price is a lower bound, and says so.
    def trace_cost_text(row)
      return UNKNOWN if row.cost.nil?

      row.cost_complete ? cost_text(row.cost) : "at least #{cost_text(row.cost)}"
    end

    def duration_text(milliseconds)
      return UNKNOWN if milliseconds.nil?

      milliseconds < SECOND_MS ? "#{milliseconds} ms" : "#{number_with_precision(milliseconds / SECOND_MS.to_f, precision: 2)} s"
    end

    def count_text(count)
      count.nil? ? UNKNOWN : number_with_delimiter(count)
    end

    def time_text(time)
      tag.time(time.utc.strftime("%Y-%m-%d %H:%M:%S UTC"), datetime: time.utc.iso8601(3))
    end

    # Indents a string that holds JSON, and leaves any other text alone.
    def readable(text)
      parsed = JSON.parse(text)
      parsed.is_a?(Hash) || parsed.is_a?(Array) ? JSON.pretty_generate(parsed) : text
    rescue JSON::ParserError
      text
    end

    def json_text(value)
      JSON.pretty_generate(value)
    end

    def snippet(text)
      text.to_s.squish.truncate(SNIPPET_LENGTH)
    end

    # Position of a record on the timeline. Drawn as SVG attributes, since the
    # security policy blocks inline styles.
    def timeline_bar(record, timeline)
      offset = (record.started_at - timeline.started_at) * SECOND_MS
      width = [ record.duration_ms * TIMELINE_WIDTH / timeline.span_ms, MINIMUM_BAR ].max
      left = [ offset * TIMELINE_WIDTH / timeline.span_ms, TIMELINE_WIDTH - width ].min
      tag.svg(tag.rect(x: left.round(2), y: 0, width: width.round(2), height: 4, rx: 0.4),
              viewBox: "0 0 #{TIMELINE_WIDTH.to_i} 4", preserveAspectRatio: "none", class: "bar", "aria-hidden": true)
    end

    # What the person typed, kept when a form comes back with an error.
    def text_value(name)
      params[name] if params[name].is_a?(String)
    end

    def replay_status_text(replay)
      return "No result after #{Replay::STALLED_AFTER.inspect}" if replay.stalled?

      { "queued" => "Waiting for a worker", "running" => "Running", "succeeded" => "Finished",
        "diverged" => "Diverged", "failed" => "Failed" }.fetch(replay.status)
    end

    # Why the replay button is disabled, or nil when it works.
    def replay_unavailable_reason(call)
      return "Replay is off. Add model names to config.replay_models." if FlightRecorder.config.replay_models.empty?

      call.replay_blocker
    end
  end
end
