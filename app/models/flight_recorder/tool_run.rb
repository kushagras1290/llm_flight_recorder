# frozen_string_literal: true

module FlightRecorder
  # One execution of a tool, matched to its call by +tool_call_id+.
  class ToolRun < ApplicationRecord
    scope :oldest_first, -> { order(:started_at, :id) }

    def failed?
      error_class.present?
    end
  end
end
