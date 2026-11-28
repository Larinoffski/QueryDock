# Cache store for Rails `rate_limit` that fails open: when the cache is unavailable (Redis briefly
# down) the request is let through instead of failing with a 500 (or a NoMethodError on a nil
# count). The failure is logged and reported. Passed as `store:` by every rate_limit call.
class RateLimitStore
  def initialize(store = nil)
    @store = store
  end

  # Returns the new count, or nil when the cache failed (Rails then lets the request through).
  def increment(name, amount = 1, **options)
    count = store.increment(name, amount, **options)
    report(nil, "increment returned nil") if count.nil?
    count
  rescue StandardError => error
    report(error)
    nil
  end

  private
    def store = @store || Rails.cache

    def report(error, message = nil)
      error ||= RuntimeError.new(message)
      Rails.logger.warn("Rate limit store unavailable, failing open: #{error.class}: #{error.message}")
      Rails.error.report(error, handled: true, severity: :warning, context: { source: "rate_limit" })
    end
end
