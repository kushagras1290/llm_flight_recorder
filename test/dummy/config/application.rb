# frozen_string_literal: true

require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "llm_flight_recorder"

module Dummy
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.load_defaults 8.1
    config.eager_load = true
    config.secret_key_base = "test-only"
    config.hosts.clear
    config.logger = Logger.new(File.join(root, "log/test.log"))
    config.active_job.queue_adapter = :test
    config.cache_store = :null_store
    config.consider_all_requests_local = false
    config.action_dispatch.show_exceptions = :rescuable
    config.action_controller.allow_forgery_protection = false
    config.active_support.deprecation = :raise
  end
end
