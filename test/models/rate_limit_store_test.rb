require "test_helper"

class RateLimitStoreTest < ActionDispatch::IntegrationTest
  class BrokenStore < ActiveSupport::Cache::MemoryStore
    attr_writer :mode

    def increment(*)
      raise Redis::CannotConnectError, "down" if @mode == :raise

      nil
    end
  end

  setup { @reported = [] }

  test "delegates to the cache and returns the count" do
    store = RateLimitStore.new(ActiveSupport::Cache::MemoryStore.new)

    assert_equal 1, store.increment("k", 1, expires_in: 60)
    assert_equal 2, store.increment("k", 1, expires_in: 60)
  end

  test "fails open and reports when the cache raises" do
    assert_reports_failure(:raise)
  end

  test "fails open and reports when the cache returns nil" do
    assert_reports_failure(:nil)
  end

  test "fail closed: a raising or nil cache counts as over any limit and is reported" do
    %i[raise nil].each do |mode|
      store = RateLimitStore.new(BrokenStore.new.tap { |broken| broken.mode = mode }, fail_closed: true)

      assert_equal Float::INFINITY, store.increment("k", 1, expires_in: 60)
    end
  end

  test "sign-in is refused, not allowed, when the cache cannot count" do
    broken = BrokenStore.new.tap { |store| store.mode = :raise }
    with_class_method(Rails, :cache, -> { broken }) do
      post session_path, params: { email_address: users(:alice).email_address, password: SessionTestHelper::PASSWORD }
    end

    assert_redirected_to new_session_path
    assert_equal "Too many attempts. Try again later.", flash[:alert]
  end

  test "API requests are served when the cache cannot count" do
    broken = BrokenStore.new.tap { |store| store.mode = :raise }
    with_class_method(Rails, :cache, -> { broken }) do
      get "/v1/results", params: { source: "google", query: "coffee" }, headers: { "Authorization" => "Bearer #{ApiKeyTestHelper::TOKENS.fetch(:acme)}" }
    end

    assert_response :success
  end

  private
    def assert_reports_failure(mode)
      subscriber = Class.new { attr_reader :errors; def initialize = @errors = []; def report(error, **) = @errors << error }.new
      Rails.error.subscribe(subscriber)
      store = RateLimitStore.new(BrokenStore.new.tap { |broken| broken.mode = mode })

      assert_nil store.increment("k", 1, expires_in: 60)
      assert_equal 1, subscriber.errors.size
    ensure
      Rails.error.unsubscribe(subscriber)
    end
end
