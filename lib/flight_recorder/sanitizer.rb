# frozen_string_literal: true

module FlightRecorder
  # Redacts, removes bytes a database rejects, and truncates. One instance
  # serves one record, and remembers whether any of its strings was cut.
  class Sanitizer
    REDACTED = "[REDACTED]"
    JSON_START = /\A\s*[\[{"]/
    NOT_JSON = Object.new.freeze
    private_constant :JSON_START, :NOT_JSON

    # Returns +value+ as valid UTF-8 without null bytes.
    def self.clean(value)
      text = value.to_s
      text =
        case text.encoding
        when Encoding::UTF_8 then text
        when Encoding::BINARY then text.dup.force_encoding(Encoding::UTF_8)
        else text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "")
        end
      text.scrub("").delete("\0")
    end

    def initialize(config = FlightRecorder.config)
      @max_bytes = config.max_content_bytes
      @redactor = config.redactor
      names = config.redact_keys.map { |key| normalize_key(key) }
      @key_pattern = Regexp.union(names) if names.any?
      @incomplete = false
    end

    # Whether a string was cut or could not be inspected, which makes its
    # record non-replayable.
    def incomplete?
      @incomplete
    end

    # Returns a redacted, clean and truncated copy of a JSON-like +value+.
    def call(value)
      case value
      when String then truncate(redact(value))
      when Hash then redact_hash(value) { |item| call(item) }
      when Array then value.map { |item| call(item) }
      else redact(value)
      end
    end

    private

    def redact(value)
      case value
      when String then redact_text(self.class.clean(value))
      when Hash then redact_hash(value) { |item| redact(item) }
      when Array then value.map { |item| redact(item) }
      when Numeric then redact_number(value)
      else value
      end
    end

    def redact_hash(hash)
      hash.to_h do |key, item|
        name = self.class.clean(key)
        [ apply_redactor(name), sensitive_key?(name) ? REDACTED : yield(item) ]
      end
    end

    # Tool results reach the model as JSON strings, so a string that parses is
    # redacted by key. It keeps its original bytes when nothing was masked.
    def redact_text(text)
      parsed = parse(text)
      return apply_redactor(text) if parsed.equal?(NOT_JSON)

      redacted = redact(parsed)
      redacted == parsed ? text : JSON.generate(redacted)
    rescue JSON::NestingError
      @incomplete = true
      REDACTED
    end

    # A phone number in a tool argument may be an Integer, which a pattern
    # written for text would otherwise never see.
    def redact_number(number)
      return number unless @redactor

      text = number.to_s
      redacted = apply_redactor(text)
      redacted == text ? number : redacted
    end

    def parse(text)
      return NOT_JSON unless text.match?(JSON_START)

      JSON.parse(text)
    rescue JSON::NestingError
      raise
    rescue JSON::ParserError
      NOT_JSON
    end

    def apply_redactor(text)
      return text unless @redactor

      redacted = @redactor.call(text.dup)
      return redacted if redacted.is_a?(String)

      raise RedactorError, "The redactor must return a String, got #{redacted.class}"
    end

    def truncate(text)
      return text if text.bytesize <= @max_bytes

      @incomplete = true
      text.byteslice(0, @max_bytes).scrub("")
    end

    def sensitive_key?(name)
      @key_pattern&.match?(normalize_key(name))
    end

    # Makes +apiKey+, +API-Key+ and +api_key+ the same name.
    def normalize_key(key)
      key.to_s.downcase.gsub(/[^[:alnum:]]/, "")
    end
  end
end
