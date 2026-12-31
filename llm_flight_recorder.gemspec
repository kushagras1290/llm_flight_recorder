# frozen_string_literal: true

require_relative "lib/flight_recorder/version"

Gem::Specification.new do |spec|
  spec.name = "llm_flight_recorder"
  spec.version = FlightRecorder::VERSION
  spec.authors = [ "Kushagra Singh" ]
  spec.summary = "Record RubyLLM calls, replay them on other models, and turn bad responses into tests."
  spec.description = "A mountable Rails engine that records RubyLLM chat calls and tool runs, replays them on " \
                     "other models with stubbed tools, and exports bad responses as RubyLLM evaluation cases."
  spec.homepage = "https://github.com/kushagras1290/llm_flight_recorder"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir[
    "{app,config,lib,sig}/**/*", "CHANGELOG.md", "LICENSE.txt", "README.md"
  ].select { |path| File.file?(path) }
  spec.require_paths = [ "lib" ]

  spec.add_dependency "actionpack", "~> 8.1"
  spec.add_dependency "activejob", "~> 8.1"
  spec.add_dependency "activerecord", "~> 8.1"
  spec.add_dependency "railties", "~> 8.1"
  spec.add_dependency "ruby_llm", ">= 2.3", "< 3.0"
  spec.add_dependency "turbo-rails", "~> 2.0"
end
