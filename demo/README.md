# Demo app

An app with invented data that shows the whole path: a bad answer, a replay on
another model, a saved case, and a red build. It needs no API key.

```bash
rails new recorder_demo --minimal -m path/to/llm_flight_recorder/demo/template.rb
```

Then run `bin/rails server` in the new folder and open <http://localhost:3000>.

1. Ask "Weather in Delhi?". The scripted model answers 13 degrees. The tool said 31.
2. Open the flight recorder, the trace, and its first call. Replay it on `gpt-5.5`, which answers 31.
3. Save the first call as a test. Expect `31`, and store the file as `app/evals/support_agent_regressions.yml`.
4. With the server still running, run `bin/rails "ruby_llm:eval[SupportAgentRegressionsEvaluation]"`.
   It fails, because the agent still uses the bad model.
5. Set `model "gpt-5.5"` in `app/agents/support_agent.rb` and run it again. It passes.

Ask "Weather in Mumbai?" and replay it to see a divergence: the other model looks up "Bombay".

Set `OPENAI_API_KEY` to use the real models instead.
