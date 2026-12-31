# Changelog

This project follows [semantic versioning](https://semver.org).

## 0.1.0 (unreleased)

First version, for Rails 8.1 and RubyLLM 2.3 or later.

- Records RubyLLM chat calls and tool runs, redacted before they are enqueued.
- Replays a recorded call on another model. No real tool runs.
- Exports a recorded call as a RubyLLM evaluation case, and runs it.
- Dashboard for finding, replaying and exporting calls. Closed until `authenticate` is set.
- `FlightRecorder::PruneJob` deletes recordings older than `retention`.
