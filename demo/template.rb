# frozen_string_literal: true

# Builds a demo app with invented data:
#
#   rails new recorder_demo --minimal -m path/to/llm_flight_recorder/demo/template.rb
#
# It answers from a scripted model unless OPENAI_API_KEY is set.
FILES = File.expand_path("files", __dir__)
source_paths.unshift(FILES)

gem "llm_flight_recorder", path: File.expand_path("..", __dir__)

after_bundle do
  generate "flight_recorder:install"
  directory "app", force: true
  directory "config", force: true
  directory "lib", force: true
  route <<~RUBY
    root "questions#index"
    resources :questions, only: :create
    post "/fake_llm/v1/responses", to: FakeLlm.new
  RUBY
  rails_command "db:migrate"
end
