# frozen_string_literal: true

require "rails/generators"
require "generators/flight_recorder/install/install_generator"
require "generators/ruby_llm/install/install_generator"
require "tmpdir"

# Builds the test schema from the migrations that users get: this gem's, and
# RubyLLM's own for +acts_as_chat+.
module TestDatabase
  SQLITE_FILES = Rails.root.join("db/test-#{Process.pid}.sqlite3*")

  module_function

  def prepare
    Dir.mktmpdir do |directory|
      silence_generators do
        FlightRecorder::Generators::InstallGenerator.new([], {}, destination_root: directory).copy_migration
        RubyLLM::Generators::InstallGenerator.new([], {}, destination_root: directory).create_migration_files
      end
      ActiveRecord::Migration.verbose = false
      ActiveRecord::Tasks::DatabaseTasks.purge_current("test") unless sqlite?
      ActiveRecord::MigrationContext.new(File.join(directory, "db/migrate")).migrate
    end
    Minitest.after_run { remove_files } if sqlite?
  end

  def sqlite?
    ActiveRecord::Base.connection_db_config.adapter == "sqlite3"
  end

  def remove_files
    ActiveRecord::Base.connection_handler.clear_all_connections!
    FileUtils.rm_f(Dir[SQLITE_FILES])
  end

  def silence_generators
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end
end
