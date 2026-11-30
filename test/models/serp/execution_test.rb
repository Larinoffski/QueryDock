require "test_helper"

class Serp::ExecutionTest < ActiveSupport::TestCase
  setup do
    @organization = organizations(:acme)
    @api_key = api_keys(:acme)
    @query = Serp::Query.new(source: "google", query: "coffee beans")
  end

  def run_execution(&block)
    Serp::Execution.run(@query, organization: @organization, api_key: @api_key, &(block || ->(_result) { }))
  end

  def counters = [ Usage.count(@organization), Usage.billable_count(@organization), Usage.count_for_key(@api_key) ]

  test "a served search counts and is billed once" do
    result = run_execution

    assert_equal [ 1, 1, 1 ], counters
    assert_equal "google", result.payload.dig(:request, :source)
    assert_equal %i[request results info pagination], result.payload.keys
  end

  test "a failure in the block releases the reserve and bills nothing" do
    assert_raises(RuntimeError) { run_execution { raise "render failed" } }

    assert_equal [ 0, 0, 0 ], counters
  end

  test "a failure while serving releases the reserve and bills nothing" do
    with_class_method(Serp, :search, ->(_query) { raise "generator failed" }) do
      assert_raises(RuntimeError) { run_execution }
    end

    assert_equal [ 0, 0, 0 ], counters
  end

  test "billing happens only after the block has run" do
    seen = nil
    run_execution { seen = [ Usage.count(@organization), Usage.billable_count(@organization) ] }

    assert_equal [ 1, 0 ], seen
    assert_equal 1, Usage.billable_count(@organization)
  end

  test "the free plan hard cap refuses without counting" do
    Usage.redis.call("SET", Usage.organization_key(@organization, Time.now.utc), 100)

    error = assert_raises(Serp::Execution::QuotaExceeded) { run_execution }

    assert_equal [ "free", 100 ], [ error.plan, error.limit ]
    assert_equal 0, Usage.billable_count(@organization)
  end
end
