# frozen_string_literal: true

module FlightRecorder
  # The recorded tool results a replay reads instead of running tools.
  class Tape
    Entry = Struct.new(:name, :arguments, :result, :played)
    private_constant :Entry

    # The first tool call the tape could not answer, as a Hash with +name+ and
    # +arguments+, or nil.
    attr_reader :divergence

    # +rows+ respond to #[] with "name", "arguments" and "result": ToolRun
    # records or the Hashes of an exported case.
    def initialize(rows)
      @entries = rows.map { |row| Entry.new(row["name"], row["arguments"], row["result"], false) }
      @divergence = nil
      @lock = Mutex.new
    end

    # Returns the recorded result, or nil after noting the divergence. Identical
    # calls get their results in recorded order, and the last one repeats.
    def play(name, arguments)
      wanted = Snapshot.arguments(arguments, Sanitizer.new)
      @lock.synchronize do
        matches = @entries.select { |entry| entry.name == name.to_s && entry.arguments == wanted }
        entry = matches.find { |match| !match.played } || matches.last
        if entry
          entry.played = true
          entry.result
        else
          @divergence ||= { "name" => name.to_s, "arguments" => wanted }
          nil
        end
      end
    end
  end
end
