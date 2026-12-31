# frozen_string_literal: true

module FlightRecorder
  # The counter behind the replay rate limit. It uses the host app's cache, and
  # refuses replays rather than allow unlimited ones when that cache is down.
  module RateLimitStore
    FALLBACK = ActiveSupport::Cache::MemoryStore.new
    private_constant :FALLBACK

    module_function

    def increment(name, amount = 1, **options)
      counts?(Rails.cache) ? Rails.cache.increment(name, amount, **options) || Float::INFINITY :
                             FALLBACK.increment(name, amount, **options)
    end

    def clear
      FALLBACK.clear
    end

    # A null store never counts, which would switch the limit off.
    def counts?(store)
      !store.nil? && !store.is_a?(ActiveSupport::Cache::NullStore)
    end
    private_class_method :counts?
  end
end
