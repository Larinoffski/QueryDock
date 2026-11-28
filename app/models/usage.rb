# Search usage per organization and calendar month (UTC), counted in Redis (ADR 0025).
#
# Keys: usage:org:<organization id>:<YYYY-MM> and usage:org:<organization id>:key:<api key id>:<YYYY-MM>.
# Every key carries the organization id and expires after EXPIRY, long enough for the billing flush.
class Usage
  EXPIRY = 45.days.to_i

  RESERVE = <<~LUA.freeze
    local cap = tonumber(ARGV[2])
    if cap > 0 and tonumber(redis.call("GET", KEYS[1]) or "0") >= cap then return 0 end
    for i = 1, 2 do
      redis.call("INCR", KEYS[i])
      redis.call("EXPIRE", KEYS[i], ARGV[1])
    end
    return 1
  LUA

  RELEASE = <<~LUA.freeze
    for i = 1, 2 do
      if tonumber(redis.call("GET", KEYS[i]) or "0") > 0 then redis.call("DECR", KEYS[i]) end
    end
    return 1
  LUA

  class << self
    # Prefix for every key; tests set one per parallel worker.
    attr_accessor :namespace

    def redis
      @redis ||= RedisClient.config(url: ENV.fetch("REDIS_URL")).new_pool(timeout: 1, size: ENV.fetch("RAILS_MAX_THREADS", 5).to_i)
    end

    # Counts one search for the key's organization and the key unless a hard cap is reached, in
    # one Lua script (atomic: no half-counted state, no transient refusal near the cap, and every
    # counter gets its expiry). `at` fixes the month; pass the same value to release. Returns
    # whether it counted.
    def reserve(organization, api_key, at: Time.now.utc)
      cap = organization.hard_cap? ? organization.monthly_limit : 0
      redis.call("EVAL", RESERVE, 2, organization_key(organization, at), key_key(organization, api_key, at), EXPIRY, cap) == 1
    end

    # Undoes a reserve whose search did not end in a 200. Only decrements counters that exist, so
    # it never creates a key without an expiry.
    def release(organization, api_key, at: Time.now.utc)
      redis.call("EVAL", RELEASE, 2, organization_key(organization, at), key_key(organization, api_key, at))
    end

    def count(organization, at: Time.now.utc)
      redis.call("GET", organization_key(organization, at)).to_i
    end

    def count_for_key(api_key, at: Time.now.utc)
      redis.call("GET", key_key(api_key.organization, api_key, at)).to_i
    end

    def organization_key(organization, at)
      "#{namespace}usage:org:#{organization.id}:#{period(at)}"
    end

    def key_key(organization, api_key, at)
      "#{namespace}usage:org:#{organization.id}:key:#{api_key.id}:#{period(at)}"
    end

    private
      def period(at)
        at.utc.strftime("%Y-%m")
      end
  end
end
