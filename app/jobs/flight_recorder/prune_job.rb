# frozen_string_literal: true

module FlightRecorder
  # Deletes records older than the retention setting. Schedule it daily.
  class PruneJob < ApplicationJob
    BATCH_SIZE = 1_000

    def perform
      cutoff = FlightRecorder.config.retention.ago
      delete_in_batches(Replay.where(created_at: ...cutoff))
      Call.where(started_at: ...cutoff).in_batches(of: BATCH_SIZE) { |calls| delete_calls(calls.ids) }
      delete_in_batches(ToolRun.where(started_at: ...cutoff))
    end

    private

    # A recent replay of an old call goes with it, or its foreign key would
    # keep the call for ever.
    def delete_calls(ids)
      Call.transaction do
        Replay.where(call_id: ids).delete_all
        Call.where(id: ids).delete_all
      end
    end

    def delete_in_batches(relation)
      relation.in_batches(of: BATCH_SIZE).delete_all
    end
  end
end
