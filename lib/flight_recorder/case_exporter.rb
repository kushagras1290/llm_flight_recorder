# frozen_string_literal: true

require "yaml"

module FlightRecorder
  # Turns a recorded call into a RubyLLM evaluation case: the conversation
  # without its system prompt, and the tool results that followed.
  class CaseExporter
    DOCUMENT_START = "---\n"

    class << self
      # Returns the case as a Hash of plain JSON types.
      def call(call, name:, expected_output:)
        raise ExportError, "A case needs a name" if name.blank?
        raise ExportError, "A case needs an expected output, written by a person" if expected_output.blank?
        raise NonReplayableError, call.replay_blocker if call.replay_blocker

        plain(
          "name" => Sanitizer.clean(name),
          "inputs" => { "messages" => messages(call), "tape" => tape(call) },
          "expected_output" => Sanitizer.clean(expected_output),
          "metadata" => { "recorded_call" => call.uid, "recorded_model" => call.model }
        )
      end

      # Returns a dataset file holding +cases+.
      def to_yaml(*cases)
        YAML.dump({ "cases" => cases.map { |test_case| plain(test_case) } }, line_width: -1).delete_prefix(DOCUMENT_START)
      end

      # Adds +test_case+ to the dataset at +path+, creating it when missing.
      # Existing text, comments included, is left as it is.
      def append(path, test_case)
        path = Pathname.new(path)
        existing = path.file? ? path.read(encoding: Encoding::UTF_8) : ""
        content = existing.blank? ? to_yaml(test_case) : appended(path, existing, test_case)
        path.dirname.mkpath
        path.write(content, encoding: Encoding::UTF_8)
        path
      end

      private

      def appended(path, existing, test_case)
        cases = load_cases(path, existing)
        if cases.any? { |existing_case| existing_case["name"] == test_case["name"] }
          raise ExportError, "#{path} already has a case named #{test_case["name"].inspect}"
        end

        indent = existing[/^( *)- /, 1].to_s
        item = to_yaml(test_case).delete_prefix("cases:\n").indent(indent.size)
        content = "#{existing.chomp}\n#{item}"
        return content if load_cases(path, content) == [ *cases, plain(test_case) ]

        raise ExportError, "#{path} has a layout this gem cannot extend safely. Add the case by hand"
      end

      def load_cases(path, text)
        cases = YAML.safe_load(text).then { |data| data["cases"] if data.is_a?(Hash) }
        return cases if cases.is_a?(Array)

        raise ExportError, "#{path} is not a dataset with a list of cases"
      rescue Psych::Exception => error
        raise ExportError, "#{path} cannot be read as a dataset: #{error.message}"
      end

      def messages(call)
        call.input_messages.reject { |message| message["role"] == "system" }
            .map { |message| message.slice("role", "content", "tool_calls", "tool_call_id") }
      end

      def tape(call)
        call.tape_runs.map { |run| { "name" => run.name, "arguments" => run.arguments, "result" => run.result } }
      end

      # A JSON round trip leaves only types +safe_load+ accepts, and no shared
      # objects, which YAML would write as aliases.
      def plain(value)
        JSON.parse(JSON.generate(value))
      end
    end
  end
end
