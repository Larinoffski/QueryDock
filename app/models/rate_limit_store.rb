# Cache store for Rails `rate_limit` that survives a broken cache (Redis briefly down): the failure
# is logged and reported instead of becoming a 500 (or a NoMethodError on a nil count).
#
# What happens to the request is a per-use decision:
# - fail open (default): the request is let through. For the API and the Stripe webhook, where
#   refusing everybody would be an outage and the work behind them is bounded otherwise.
# - fail closed (`fail_closed: true`): the request counts as over the limit. For sign-in, sign-up
#   and password reset, where the limit is what stops password guessing and email floods.
class RateLimitStore
  def initialize(store = nil, fail_closed: false)
    @store = store
    @fail_closed = fail_closed
  end

  # Returns the new count; when the cache failed, nil (Rails lets the request through) or an
  # infinite count (Rails refuses it).
  def increment(name, amount = 1, **options)
    count = store.increment(name, amount, **options)
    return count unless count.nil?

    report(RuntimeError.new("rate limit increment returned nil"))
  rescue StandardError => error
    report(error)
  end

  private
    def store = @store || Rails.cache

    def report(error)
      Rails.logger.warn("Rate limit store unavailable, failing #{@fail_closed ? "closed" : "open"}: #{error.class}: #{error.message}")
      Rails.error.report(error, handled: true, severity: :warning, context: { source: "rate_limit" })
      @fail_closed ? Float::INFINITY : nil
    end
end
