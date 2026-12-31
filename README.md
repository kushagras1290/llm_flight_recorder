# LLM Flight Recorder

Records the [RubyLLM](https://rubyllm.com) calls of a Rails app, replays them on other models without
running your tools, and turns bad responses into tests.

1. **Record.** Every chat call and tool run is redacted, then saved by a background job.
2. **Replay.** Pick a recorded call and run it on another model. Tools answer from the recording, so nothing is
   booked, sent or charged twice.
3. **Test.** Save the call as an evaluation case. Your current agent runs against it in CI.

It needs Ruby 3.2, Rails 8.1 and RubyLLM 2.3 or later (below 3.0).

## Install

The gem is not on RubyGems yet, so install it from GitHub:

```ruby
# Gemfile
gem "llm_flight_recorder", github: "kushagras1290/llm_flight_recorder"
```

```bash
bundle install
bin/rails generate flight_recorder:install
bin/rails db:migrate
```

The dashboard is at `/flight_recorder`. It shows customer conversations, so it answers 403 in every
environment until you say who may open it:

```ruby
# config/initializers/flight_recorder.rb
FlightRecorder.configure do |config|
  config.authenticate = lambda do |request|
    user = request.env["warden"]&.user
    user if user&.admin?
  end
  config.replay_models = ["gpt-5.5"]
end
```

Return the user rather than `true`: the replay rate limit then counts per user instead of per IP address.

Last, schedule the job that deletes old recordings. With Solid Queue:

```yaml
# config/recurring.yml
production:
  flight_recorder_prune:
    class: FlightRecorder::PruneJob
    schedule: every day at 3am
```

[demo/](demo/README.md) builds an app with invented data to try all of this without an API key.

## Settings

A wrong value stops the app at boot.

| Setting | Default | Meaning |
| --- | --- | --- |
| `enabled` | `true` | Turns capture on or off |
| `sample_rate` | `1.0` | Share of traces kept. Chosen per trace, so a trace is never half recorded |
| `max_content_bytes` | `65_536` | Longest stored string. A cut string makes its call non-replayable |
| `redact_keys` | password, token, secret, api_key, authorization, email, phone | Hash keys whose values are masked. Matches part of a key and ignores case and punctuation, so `token` also masks `max_tokens`, and `api_key` masks `apiKey` |
| `redactor` | `nil` | Callable applied to every stored string. Must return a String |
| `queue_name` | `:default` | Active Job queue for writes and replays |
| `retention` | `30.days` | Age at which `PruneJob` deletes a record |
| `authenticate` | `nil` | Callable given the request. `nil` or a falsy result answers 403 |
| `replay_models` | `[]` | Models a call may be replayed on. Empty turns replay off |
| `replay_max_rounds` | `10` | Most tool rounds in one replay |
| `replays_per_minute` | `10` | Replays one user may start in a minute |

## Privacy

Masking happens before anything reaches the queue. Key matching covers tool arguments, tool results and JSON
inside strings. It cannot find personal data in free text, so add a `redactor` for that:

```ruby
config.redactor = ->(text) { text.gsub(/\b\d{10}\b/, "[PHONE]") }
```

Tool names, descriptions and schemas are stored as they are, because they are your code.

## Traces

Calls are grouped in this order: by `RubyLLM.workflow` ID, by `acts_as_chat` record, or by chat object. A
conversation that builds a new chat object for each request becomes one trace when you give it a stable ID:

```ruby
RubyLLM.workflow("support", id: "ticket-#{ticket.id}") { SupportAgent.new.ask(question) }
```

Each fallback attempt is a call of its own in the same trace.

## Replay

Use the button on a call's page, or Ruby:

```ruby
call = FlightRecorder::Call.find_by!(uid: "…")
replay = call.replays.create!(uid: SecureRandom.uuid, model: "gpt-5.5")
FlightRecorder::ReplayRunner.call(replay).status # => "succeeded", "diverged" or "failed"
```

A replay **diverges** when the model asks for a tool call that was not recorded. That is a finding, not an error:
the other model chose a different action. Its name and arguments are saved.

Read a comparison with care. The recorded side adds up the calls from the same point until the model answered, without
tool time. The new model sees redacted text, so an answer that needed a masked value will differ. Models are
not deterministic, so one replay is a sample, not proof.

## Regression tests

Save a call as a case from its page, or in development:

```ruby
test_case = FlightRecorder::CaseExporter.call(call, name: "delhi_weather", expected_output: "States that Delhi is 31 degrees")
FlightRecorder::CaseExporter.append("app/evals/support_agent_regressions.yml", test_case)
```

One [RubyLLM evaluation](https://rubyllm.com/evaluations/) per agent runs the file:

```ruby
# app/evals/support_agent_regressions_evaluation.rb
class SupportAgentRegressionsEvaluation < RubyLLM::Evaluation
  dataset "app/evals/support_agent_regressions.yml"

  def perform(input)
    FlightRecorder::CaseRunner.call(SupportAgent.new, input)
  end
end
```

```bash
bin/rails "ruby_llm:eval[SupportAgentRegressionsEvaluation]"
```

The command fails unless every case passes, so it works as a CI step. It runs your **current** prompt, model and tool
schemas against recorded tool results.

- You write the expected output. The recorded response was the bad one.
- A diverged case is an error. Record a new trace and replace the case.
- Runs cost money: the agent calls its real model, and so does RubyLLM's default grader. Add `evaluator false` and an
  `assertions` method when plain Ruby can judge the answer.
- Review each case before you commit it. It puts production text into Git.

## When something fails

Losing a recording is always preferred to affecting your app. If the snapshot, the redactor or the queue fails, the
error goes to `Rails.error` and the LLM call carries on. The job that saves a recording tries 5 times.

| Symptom | Check |
| --- | --- |
| Nothing is recorded | A worker runs on `queue_name`, `enabled` is true, and `RubyLLM.config.instrumenter` is not overridden |
| The dashboard answers 403 | `authenticate` is set and returns a truthy value |
| Calls appear without tool runs | Jobs are still queued, or the tools run on the provider's side |
| One conversation is split into several traces | Wrap the work in `RubyLLM.workflow` with a stable ID |
| The replay button is disabled | `replay_models` is empty, the call was cut or has an attachment, or a later tool run in the trace failed or was cut |
| Every replay diverges | A tool argument holds a timestamp or a random value |
| Replays answer 429 when nobody replayed | `Rails.cache` is down. The limit refuses rather than let replays through uncounted |
| Cost is unknown | RubyLLM has no price for the model |

## Overhead

Time added to one LLM call with a 16 KB history of 24 messages, enqueue to Solid Queue included. Two runs of 2,000
calls each on an Apple M5 with Ruby 4.1 and Rails 8.1.4.1, the database on the same machine, and no `redactor`:

| Database | Median | p95 |
| --- | --- | --- |
| SQLite | 0.3 ms | 0.5 ms |
| PostgreSQL 17 | 0.4 ms | 0.6 to 0.7 ms |

Solid Queue sends 6 statements per enqueue, so a database on another host adds about 6 network round trips. Measure
your own app with `RAILS_ENV=production bin/rails runner` and
[overhead.rb](test/benchmark/overhead.rb), on a throwaway database.

## Limits in 0.1

- Only chat calls are recorded, not embeddings, images or audio.
- Attachments are not stored, and a call that has one cannot be replayed.
- Tools that run on the provider's side, such as hosted web search, are not replayed.
- A tool that ended the turn with `halt` returns a normal result on replay, so the model answers once more.
- A background tool's result arrives later, so its run cannot be replayed. A tool waiting for approval is recorded
  once it has run.
- MySQL is not tested.

## Development

```bash
bundle install
bundle exec rake test
DATABASE_URL=postgresql://localhost/flight_test bundle exec rake test
bundle exec rubocop
bundle exec rbs -r pathname -I sig -I test/sig validate
```

The PostgreSQL run empties the database it is given. No test needs an API key.

## License

[MIT](LICENSE.txt)
