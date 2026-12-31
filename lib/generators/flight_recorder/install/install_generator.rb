# frozen_string_literal: true

require "rails/generators"
require "rails/generators/active_record"

module FlightRecorder
  module Generators
    # Copies the migration, writes the initializer and mounts the engine.
    class InstallGenerator < Rails::Generators::Base
      include ActiveRecord::Generators::Migration

      MOUNT = 'mount FlightRecorder::Engine, at: "/flight_recorder"'

      source_root File.expand_path("templates", __dir__)
      desc "Installs LLM Flight Recorder: migration, initializer and route."

      def copy_migration
        migration_template "create_flight_recorder_tables.rb",
                           File.join(db_migrate_path, "create_flight_recorder_tables.rb"), skip: true
      end

      def create_initializer
        copy_file "flight_recorder.rb", "config/initializers/flight_recorder.rb"
      end

      def mount_engine
        routes = File.join(destination_root, "config/routes.rb")
        return say_status(:skip, "FlightRecorder::Engine is already mounted", :yellow) if mounted?(routes)

        route MOUNT
      end

      def show_next_steps
        say <<~TEXT

          Next:
            1. Run bin/rails db:migrate
            2. Set config.authenticate in config/initializers/flight_recorder.rb.
               The dashboard answers 403 until you do.
            3. Schedule FlightRecorder::PruneJob daily, or old recordings are never deleted.

        TEXT
      end

      private

      def mounted?(routes)
        File.exist?(routes) && File.read(routes).match?(/^\s*mount FlightRecorder::Engine/)
      end
    end
  end
end
