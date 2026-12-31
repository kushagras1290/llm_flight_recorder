# frozen_string_literal: true

module FlightRecorder
  # One page of traces, newest first. A trace is listed by its latest call, and
  # pages continue from that call's +started_at+ and +id+.
  class TraceList
    PAGE_SIZE = 50
    SUGGESTION_SAMPLE = 1_000
    CURSOR = /\A(?<started_at>[^_]+)_(?<id>\d+)\z/
    LIST_COLUMNS = %i[id uid trace_uid agent_name model response error_class started_at].freeze

    Row = Data.define(:latest, :calls_count, :cost, :cost_complete, :failed)

    NEWEST_OF_TRACE = <<~SQL.squish
      NOT EXISTS (
        SELECT 1 FROM flight_recorder_calls newer
        WHERE newer.trace_uid = flight_recorder_calls.trace_uid
          AND (newer.started_at > flight_recorder_calls.started_at
               OR (newer.started_at = flight_recorder_calls.started_at AND newer.id > flight_recorder_calls.id))
      )
    SQL
    BEFORE_CURSOR = <<~SQL.squish
      flight_recorder_calls.started_at < :started_at
      OR (flight_recorder_calls.started_at = :started_at AND flight_recorder_calls.id < :id)
    SQL
    FAILED_TRACE = <<~SQL.squish
      EXISTS (SELECT 1 FROM flight_recorder_calls failed
              WHERE failed.trace_uid = flight_recorder_calls.trace_uid AND failed.error_class IS NOT NULL)
      OR EXISTS (SELECT 1 FROM flight_recorder_tool_runs failed
                 WHERE failed.trace_uid = flight_recorder_calls.trace_uid AND failed.error_class IS NOT NULL)
    SQL
    private_constant :NEWEST_OF_TRACE, :BEFORE_CURSOR, :FAILED_TRACE, :LIST_COLUMNS

    attr_reader :agent, :model, :errors_only, :from, :to

    def initialize(agent: nil, model: nil, errors_only: false, from: nil, to: nil, cursor: nil)
      @agent = agent.presence
      @model = model.presence
      @errors_only = errors_only
      @from = parse_date(from)
      @to = parse_date(to)
      @cursor = parse_cursor(cursor)
    end

    def rows
      @rows ||= begin
        totals = totals_by_trace
        failed_tools = ToolRun.where(trace_uid: page.map(&:trace_uid)).where.not(error_class: nil).distinct.pluck(:trace_uid)
        page.map do |call|
          count, cost, priced, failed = totals.fetch(call.trace_uid)
          Row.new(latest: call, calls_count: count, cost:, cost_complete: priced == count,
                  failed: failed.positive? || failed_tools.include?(call.trace_uid))
        end
      end
    end

    # The cursor of the next page, or nil on the last one.
    def next_cursor
      return if calls.size <= PAGE_SIZE

      last = page.last
      "#{last.started_at.utc.iso8601(Snapshot::TIME_PRECISION)}_#{last.id}"
    end

    def filtered?
      [ agent, model, from, to ].any? || errors_only
    end

    # Names seen in recent calls. A DISTINCT over the whole table would scan it.
    def suggestions(column)
      recent = Call.order(started_at: :desc).limit(SUGGESTION_SAMPLE).select(column)
      Call.from(recent, :recent).where("recent.#{Call.connection.quote_column_name(column)} IS NOT NULL")
          .distinct.pluck(Arel.sql("recent.#{Call.connection.quote_column_name(column)}")).sort
    end

    private

    def page
      calls.first(PAGE_SIZE)
    end

    def calls
      @calls ||= begin
        scope = Call.select(*LIST_COLUMNS).where(NEWEST_OF_TRACE)
        scope = scope.where(matching_call.arel.exists) if [ agent, model, from, to ].any?
        scope = scope.where(FAILED_TRACE) if errors_only
        scope = scope.where(BEFORE_CURSOR, @cursor) if @cursor
        scope.order(started_at: :desc, id: :desc).limit(PAGE_SIZE + 1).to_a
      end
    end

    # One call of the trace has to meet every filter.
    def matching_call
      scope = Call.from("flight_recorder_calls matching").select("1")
                  .where("matching.trace_uid = flight_recorder_calls.trace_uid")
      scope = scope.where("matching.agent_name = ?", agent) if agent
      scope = scope.where("matching.model = ?", model) if model
      scope = scope.where("matching.started_at >= ?", from.beginning_of_day) if from
      scope = scope.where("matching.started_at < ?", to.next_day.beginning_of_day) if to
      scope
    end

    def totals_by_trace
      Call.where(trace_uid: page.map(&:trace_uid)).group(:trace_uid)
          .pluck(:trace_uid, Arel.sql("COUNT(*)"), Arel.sql("SUM(cost)"), Arel.sql("COUNT(cost)"),
                 Arel.sql("COUNT(error_class)"))
          .to_h { |trace_uid, *totals| [ trace_uid, totals ] }
    end

    def parse_date(value)
      Date.iso8601(value) if value.present?
    rescue Date::Error
      nil
    end

    def parse_cursor(value)
      match = CURSOR.match(value.to_s) or return
      { started_at: Time.iso8601(match[:started_at]), id: match[:id].to_i }
    rescue ArgumentError
      nil
    end
  end
end
