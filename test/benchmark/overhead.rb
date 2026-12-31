# frozen_string_literal: true

# Measures the time this gem adds to one LLM call with a 16 KB history,
# enqueue included. Run it inside an app, so it uses that app's queue:
#
#   RAILS_ENV=production bin/rails runner path/to/test/benchmark/overhead.rb
#
# It enqueues ITERATIONS jobs and removes nothing, so use a throwaway database.
require "ruby_llm/test_helper"

ITERATIONS = 2_000
WARMUP = 200
HISTORY_BYTES = 16 * 1024
include RubyLLM::TestHelper

def history_message(index)
  record = { id: index, city: "Delhi", email: "asha@example.com", note: "The customer asked about the weather. " * 18 }
  { role: index.even? ? :user : :assistant, content: index % 4 == 3 ? JSON.generate(record) : record[:note] }
end

def captured_payload
  chat = RubyLLM.chat(model: "gpt-5.4-mini")
  size = 0
  index = 0
  while size < HISTORY_BYTES
    message = history_message(index)
    chat.add_message(message)
    size += message[:content].bytesize
    index += 1
  end
  payload = nil
  capture = ->(*, event) { payload = event }
  stub_replies "It is 31 degrees in Delhi.", cost: 0.01
  ActiveSupport::Notifications.subscribed(capture, "chat.ruby_llm") { chat.ask("And tomorrow?") }
  [ payload, size, index ]
end

def measure
  Array.new(WARMUP + ITERATIONS) do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
  end.drop(WARMUP).sort
end

def report(label, times)
  p50, p95, p99 = [ 0.50, 0.95, 0.99 ].map { |share| times[(times.size * share).ceil - 1] }
  puts format("%-22s p50 %.2f ms   p95 %.2f ms   p99 %.2f ms", label, p50, p95, p99)
end

payload, bytes, messages = captured_payload
subscriber = FlightRecorder::Subscriber.new
now = Time.current
puts "Ruby #{RUBY_VERSION}, Rails #{Rails.version}, #{ActiveRecord::Base.connection_db_config.adapter}, " \
     "#{ActiveJob::Base.queue_adapter.class.name}, #{messages} messages, #{bytes} bytes, #{ITERATIONS} runs"
report "Snapshot", measure { FlightRecorder::Snapshot.call(payload, started_at: now, finished_at: now) }
report "Snapshot and enqueue", measure { subscriber.chat(payload, now, now) }
