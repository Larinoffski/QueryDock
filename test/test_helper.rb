ENV["RAILS_ENV"] ||= "test"

require "simplecov"
SimpleCov.start "rails" do
  enable_coverage :line
  # System tests run in a second process (SYSTEM_TESTS=1) and merge into the same report; only the
  # full unit run enforces the minimum.
  command_name ENV["SYSTEM_TESTS"] ? "system" : "unit"
  minimum_coverage line: 90 unless ENV["SYSTEM_TESTS"]
  skip "/test/"
end

require_relative "../config/environment"

# Tests wipe tables through fixtures. Refuse to run against anything but a *_test database
# (checked before parallel workers rename it to querydock_test-N).
database = ActiveRecord::Base.connection_db_config.database
abort "Refusing to run tests against database #{database.inspect}: its name must end with _test." unless database.to_s.end_with?("_test")

require "rails/test_help"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/api_key_test_helper"
require_relative "test_helpers/stripe_test_helper"
require_relative "test_helpers/saml_test_helper"
require "webmock/minitest"

# No external HTTP in tests. stripe-mock (Stripe API stub) and localhost (system tests) are allowed.
WebMock.disable_net_connect!(allow_localhost: true, allow: [ URI(ENV.fetch("STRIPE_API_BASE")).host ])

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)
    parallelize_setup do |worker|
      SimpleCov.command_name "#{SimpleCov.command_name}-#{worker}"
      Usage.namespace = "test#{worker}:"
    end
    parallelize_teardown { |_worker| SimpleCov.result }

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Redis counters and the shared SERP cache must not leak between tests.
    setup do
      Usage.namespace ||= "test:"
      Usage.redis.call("DEL", *Usage.redis.call("KEYS", "#{Usage.namespace}*").presence || [ "none" ])
      Rails.cache.clear
    end

    include StripeTestHelper

    # Add more helper methods to be used by all tests here...

    # Replaces a class method for the duration of the block (Minitest 6 no longer ships Object#stub).
    def with_class_method(klass, name, implementation)
      original = klass.method(name)
      klass.define_singleton_method(name, &implementation)
      yield
    ensure
      klass.define_singleton_method(name, original)
    end
  end
end
