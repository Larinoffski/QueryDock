# Search usage per organization and calendar month (UTC), counted in Redis (ADR 0026).
#
# Keys: usage:org:<organization id>:<YYYY-MM> and usage:org:<organization id>:key:<api key id>:<YYYY-MM>.
# Every key carries the organization id and expires after EXPIRY, long enough for the billing flush.
class Usage
  EXPIRY = 45.days.to_i

  class << self
    # Prefix for every key; tests set one per parallel worker.
    attr_accessor :namespace

    def redis
      @redis ||= RedisClient.config(url: ENV.fetch("REDIS_URL")).new_pool(timeout: 1, size: ENV.fetch("RAILS_MAX_THREADS", 5).to_i)
    end

    # Counts one search for the key's organization unless a hard cap is reached. Atomic through
    # INCR: when the new value is over the cap the increment is undone. Returns whether it counted.
    def reserve(organization, api_key, at: Time.now.utc)
      org_key = organization_key(organization, at)
      count = increment(org_key)
      if organization.hard_cap? && count > organization.monthly_limit
        redis.call("DECR", org_key)
        return false
      end
      increment(key_key(organization, api_key, at))
      true
    end

    # Undoes a reserve whose search did not end in a 200.
    def release(organization, api_key, at: Time.now.utc)
      redis.pipelined do |pipeline|
        pipeline.call("DECR", organization_key(organization, at))
        pipeline.call("DECR", key_key(organization, api_key, at))
      end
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

      def increment(key)
        count, = redis.pipelined do |pipeline|
          pipeline.call("INCR", key)
          pipeline.call("EXPIRE", key, EXPIRY)
        end
        count
      end
  end
end
