# frozen_string_literal: true

require "bundler/gem_tasks"

LOAD_TESTS = "ARGV.each { |file| require File.expand_path(file) }"

# Rake::TestTask breaks when the path of the checkout holds a space.
desc "Run the tests, or only TEST=path"
task :test do
  ruby "-Itest", "-e", LOAD_TESTS, "--", *FileList[ENV.fetch("TEST", "test/**/*_test.rb")], verbose: false
end

task default: :test
