# frozen_string_literal: true

module FlightRecorder
  # The calls of one trace in order, each with the tool runs it asked for.
  class Timeline
    PAGE_SIZE = 50

    # +record+ is a Call, or a ToolRun whose call is not on this page.
    Entry = Data.define(:record, :tool_runs)

    attr_reader :trace_uid, :offset

    def initialize(trace_uid, offset: 0)
      @trace_uid = trace_uid
      @offset = [ offset, 0 ].max
    end

    def entries
      @entries ||= begin
        runs = tool_runs.group_by(&:tool_call_id)
        with_runs = calls.map { |call| Entry.new(record: call, tool_runs: runs.values_at(*call.tool_call_ids).compact.flatten) }
        placed = with_runs.flat_map(&:tool_runs).to_set
        unplaced = tool_runs.reject { |run| placed.include?(run) }.map { |run| Entry.new(record: run, tool_runs: []) }
        (with_runs + unplaced).sort_by { |entry| entry.record.started_at }
      end
    end

    def calls
      page.first(PAGE_SIZE)
    end

    def next_offset
      offset + PAGE_SIZE if page.size > PAGE_SIZE
    end

    def previous_offset
      [ offset - PAGE_SIZE, 0 ].max if offset.positive?
    end

    def started_at
      records.map(&:started_at).min
    end

    # Milliseconds from the first start to the last finish on this page.
    def span_ms
      finish = records.map { |record| record.started_at + (record.duration_ms / 1000.0) }.max
      [ ((finish - started_at) * 1000).round, 1 ].max
    end

    private

    def records
      calls + tool_runs
    end

    def page
      @page ||= Call.where(trace_uid:).oldest_first.offset(offset).limit(PAGE_SIZE + 1).to_a
    end

    # Runs that started while this page's calls were the current ones.
    def tool_runs
      @tool_runs ||= begin
        scope = ToolRun.where(trace_uid:).oldest_first
        scope = scope.where(started_at: calls.first.started_at..) if offset.positive? && calls.any?
        scope = scope.where(started_at: ...page.last.started_at) if next_offset
        scope.to_a
      end
    end
  end
end
