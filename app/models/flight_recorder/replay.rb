# frozen_string_literal: true

module FlightRecorder
  # One run of a recorded call on another model.
  class Replay < ApplicationRecord
    STATUSES = %w[queued running succeeded diverged failed].freeze
    PENDING_STATUSES = %w[queued running].freeze
    STALLED_AFTER = 15.minutes

    belongs_to :call, inverse_of: :replays

    validates :status, inclusion: { in: STATUSES }
    validates :model, presence: true

    def to_param
      uid
    end

    # Moves a queued replay to running. Returns false when another worker did.
    def claim
      claimed = self.class.where(id:, status: "queued").update_all(status: "running", updated_at: Time.current) == 1
      reload if claimed
      claimed
    end

    def pending?
      PENDING_STATUSES.include?(status)
    end

    # A worker that died leaves its replay pending for ever.
    def stalled?
      pending? && updated_at < STALLED_AFTER.ago
    end
  end
end
