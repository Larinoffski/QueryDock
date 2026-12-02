require "test_helper"

# Proves the auxiliary gems are wired, not just installed.
class StackTest < ActiveSupport::TestCase
  test "WebMock blocks external HTTP" do
    assert_raises(WebMock::NetConnectNotAllowedError) { Net::HTTP.get(URI("https://example.com/")) }
  end

  test "stripe-mock is reachable through the Stripe client" do
    balance = Stripe::Balance.retrieve

    assert_equal "balance", balance.object
  end

  test "Redis answers through the Sidekiq client" do
    assert_equal "PONG", Sidekiq.redis { |connection| connection.call("PING") }
  end

  test "Bullet raises on N+1 in test" do
    assert_predicate Bullet, :enable?
    assert_includes UniformNotifier.active_notifiers, UniformNotifier::Raise
  end

  test "unsafe migrations are refused by strong_migrations" do
    migration = Class.new(ActiveRecord::Migration[8.1]) do
      def change
        add_index :ar_internal_metadata, :value
      end
    end

    assert_raises(StrongMigrations::UnsafeMigration) { migration.new.migrate(:up) }
  end

  test "lograge adds the request id to log lines" do
    options = Rails.application.config.lograge.custom_options.call(
      Struct.new(:payload).new({ request_id: "abc", path: "/search", params: { "controller" => "x", "action" => "y", "query" => "z" } })
    )

    assert_equal({ request_id: "abc", path: "/search", params: { "query" => "z" } }, options)
  end

  test "Pagy is available in controllers" do
    assert_includes ApplicationController.ancestors, Pagy::Method
  end

  test "application base classes load" do
    assert_operator ApplicationRecord, :abstract_class?
    assert_operator ApplicationJob, :<, ActiveJob::Base
    assert_operator ApplicationMailer, :<, ActionMailer::Base
  end
end
