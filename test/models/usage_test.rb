require "test_helper"

class UsageTest < ActiveSupport::TestCase
  setup do
    @free = organizations(:acme)
    @key = api_keys(:acme)
    @now = Time.utc(2026, 11, 28, 12)
  end

  test "reserve counts per organization and per key, keyed by organization id and UTC month" do
    assert Usage.reserve(@free, @key, at: @now)

    assert_equal 1, Usage.count(@free, at: @now)
    assert_equal 1, Usage.count_for_key(@key, at: @now)
    assert_equal 0, Usage.count(@free, at: @now + 1.month)
    assert_equal "#{Usage.namespace}usage:org:#{@free.id}:2026-11", Usage.organization_key(@free, @now)
    assert_operator Usage.redis.call("TTL", Usage.organization_key(@free, @now)), :>, 44.days.to_i
  end

  test "a hard cap refuses the search over the limit and leaves the counter at the limit" do
    Usage.redis.call("SET", Usage.organization_key(@free, @now), @free.monthly_limit)

    assert_not Usage.reserve(@free, @key, at: @now)
    assert_equal @free.monthly_limit, Usage.count(@free, at: @now)
    assert_equal 0, Usage.count_for_key(@key, at: @now)
  end

  test "a plan without a hard cap allows overage" do
    pro = organizations(:initech)
    key = ApiKey.issue!(organization: pro, name: "k")
    Usage.redis.call("SET", Usage.organization_key(pro, @now), pro.monthly_limit)

    assert Usage.reserve(pro, key, at: @now)
    assert_equal pro.monthly_limit + 1, Usage.count(pro, at: @now)
  end

  test "bill counts a served search in its own counter, with an expiry, and release never touches it" do
    Usage.reserve(@free, @key, at: @now)
    Usage.bill(@free, at: @now)
    Usage.release(@free, @key, at: @now)

    assert_equal 0, Usage.count(@free, at: @now)
    assert_equal 1, Usage.billable_count(@free, at: @now)
    assert_equal "#{Usage.namespace}billable:org:#{@free.id}:2026-11", Usage.billable_key(@free, @now)
    assert_operator Usage.redis.call("TTL", Usage.billable_key(@free, @now)), :>, 44.days.to_i
  end

  test "billable counts are per organization and month" do
    Usage.bill(@free, at: @now)

    assert_equal 0, Usage.billable_count(@free, at: @now + 1.month)
    assert_equal 0, Usage.billable_count(organizations(:globex), at: @now)
  end

  test "release undoes a reserve" do
    Usage.reserve(@free, @key, at: @now)
    Usage.release(@free, @key, at: @now)

    assert_equal 0, Usage.count(@free, at: @now)
    assert_equal 0, Usage.count_for_key(@key, at: @now)
  end

  test "concurrent reserves never exceed the cap" do
    Usage.redis.call("SET", Usage.organization_key(@free, @now), @free.monthly_limit - 5)

    results = 20.times.map { Thread.new { Usage.reserve(@free, @key, at: @now) } }.map(&:value)

    assert_equal 5, results.count(true)
    assert_equal @free.monthly_limit, Usage.count(@free, at: @now)
  end

  test "release uses the month of the reserve, even after midnight, and never creates keys" do
    last_minute = Time.utc(2026, 11, 30, 23, 59, 59)
    Usage.reserve(@free, @key, at: last_minute)
    Usage.release(@free, @key, at: last_minute)

    assert_equal 0, Usage.count(@free, at: last_minute)
    assert_empty Usage.redis.call("KEYS", "#{Usage.namespace}usage:org:#{@free.id}:*2026-12")

    Usage.release(@free, @key, at: @now + 1.month)

    assert_empty Usage.redis.call("KEYS", "#{Usage.namespace}usage:org:#{@free.id}:*2026-12")
  end

  test "every counter has an expiry and a release never drops below zero" do
    Usage.reserve(@free, @key, at: @now)
    Usage.release(@free, @key, at: @now)
    Usage.release(@free, @key, at: @now)

    assert_equal 0, Usage.count(@free, at: @now)
    Usage.redis.call("KEYS", "#{Usage.namespace}usage:org:#{@free.id}:*").each do |key|
      assert_operator Usage.redis.call("TTL", key), :>, 0, key
    end
  end

  test "a refused reserve leaves no keys behind" do
    Usage.redis.call("SET", Usage.organization_key(@free, @now), @free.monthly_limit)
    Usage.reserve(@free, @key, at: @now)

    assert_equal [ Usage.organization_key(@free, @now) ], Usage.redis.call("KEYS", "#{Usage.namespace}usage:org:#{@free.id}:*")
  end
end
