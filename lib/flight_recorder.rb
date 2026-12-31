# frozen_string_literal: true

require "rails"
# An app made with --minimal does not load all of these itself. Without Active
# Job's railtie, records have no Global ID and replays cannot be enqueued.
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "active_support/notifications"
require "ruby_llm"
require "turbo-rails"

require "flight_recorder/version"
require "flight_recorder/errors"
require "flight_recorder/configuration"
require "flight_recorder/sanitizer"
require "flight_recorder/snapshot"
require "flight_recorder/trace_identity"
require "flight_recorder/subscriber"
require "flight_recorder/tape"
require "flight_recorder/stub_tool"
require "flight_recorder/tape_chat"
require "flight_recorder/replay_runner"
require "flight_recorder/case_exporter"
require "flight_recorder/case_runner"
require "flight_recorder/rate_limit_store"
require "flight_recorder/engine"

# Records RubyLLM calls, replays them on other models without running real tools,
# and exports bad responses as evaluation cases.
module FlightRecorder
  # Workflow names that mark work done by this gem. The subscriber ignores them,
  # so a replay or a regression case never records itself.
  REPLAY_WORKFLOW = "flight_recorder.replay"
  CASE_WORKFLOW = "flight_recorder.case"
  OWN_WORKFLOWS = [ REPLAY_WORKFLOW, CASE_WORKFLOW ].freeze

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    def reset_config!
      @config = Configuration.new
    end
  end
end
