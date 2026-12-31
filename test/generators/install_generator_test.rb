# frozen_string_literal: true

require "test_helper"
require "rails/generators/test_case"

class InstallGeneratorTest < Rails::Generators::TestCase
  tests FlightRecorder::Generators::InstallGenerator
  destination Dir.mktmpdir("flight-recorder-generator")

  setup do
    prepare_destination
    FileUtils.mkdir_p(File.join(destination_root, "config"))
    File.write(File.join(destination_root, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
  end

  Minitest.after_run { FileUtils.rm_rf(destination_root) }

  test "installs the migration, the initializer and the route" do
    output = run_generator

    assert_migration "db/migrate/create_flight_recorder_tables.rb", /create_table :flight_recorder_calls/
    assert_file "config/routes.rb", /mount FlightRecorder::Engine, at: "\/flight_recorder"/
    assert_match(/403 until you do/, output)
  end

  test "a second run changes nothing" do
    2.times { run_generator }

    assert_equal 1, Dir[File.join(destination_root, "db/migrate/*.rb")].size
    assert_equal 1, File.read(File.join(destination_root, "config/routes.rb")).scan("mount ").size
  end

  test "the generated initializer is valid and keeps the dashboard closed" do
    run_generator
    load File.join(destination_root, "config/initializers/flight_recorder.rb")

    assert_nil FlightRecorder.config.authenticate
    assert_empty FlightRecorder.config.replay_models
    assert FlightRecorder.config.validate!
  end
end
