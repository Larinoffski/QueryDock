require "test_helper"

# Tenant isolation of the live dashboard: a subscription needs a signed, unexpired stream name AND a
# current membership of the connected user in that organization (ADR 0033).
class DashboardStreamTest < ActionCable::Channel::TestCase
  tests OrganizationStreamChannel

  def signed(organization, role: "member", locale: :en)
    OrganizationStreamChannel.signed_name(organization, :dashboard, locale, role:)
  end

  test "a member subscribes with a name signed for their organization" do
    stub_connection current_user: users(:carol)
    subscribe signed_stream_name: signed(organizations(:acme))

    assert_predicate subscription, :confirmed?
    assert_has_stream "organization:#{organizations(:acme).id}:dashboard:en:member"
  end

  test "a non-member with a copied name is rejected" do
    stub_connection current_user: users(:dave)
    subscribe signed_stream_name: signed(organizations(:acme))

    assert_predicate subscription, :rejected?
  end

  test "a removed member cannot subscribe again with the name they already hold" do
    name = signed(organizations(:acme))
    memberships(:carol_acme).destroy!
    stub_connection current_user: users(:carol)
    subscribe signed_stream_name: name

    assert_predicate subscription, :rejected?
  end

  test "a deactivated member cannot subscribe with the name they already hold" do
    name = signed(organizations(:acme))
    memberships(:carol_acme).deactivate!
    stub_connection current_user: users(:carol)
    subscribe signed_stream_name: name

    assert_predicate subscription, :rejected?
  end

  test "a member cannot use the admin stream" do
    stub_connection current_user: users(:carol)
    subscribe signed_stream_name: signed(organizations(:acme), role: "admin")

    assert_predicate subscription, :rejected?
  end

  test "an admin gets the admin stream" do
    stub_connection current_user: users(:bob)
    subscribe signed_stream_name: signed(organizations(:acme), role: "admin")

    assert_has_stream "organization:#{organizations(:acme).id}:dashboard:en:admin"
  end

  test "rejects unsigned, tampered and plain Turbo names" do
    stub_connection current_user: users(:alice)
    other = signed(organizations(:globex))
    tampered = "#{other.split("--").first}--#{signed(organizations(:acme)).split("--").last}"
    [ "organization:#{organizations(:acme).id}:dashboard:en:member", tampered, Turbo::StreamsChannel.signed_stream_name([ organizations(:acme), :dashboard, :en ]), "" ].each do |name|
      subscribe signed_stream_name: name

      assert_predicate subscription, :rejected?, name
    end
  end

  test "an expired name is rejected" do
    stub_connection current_user: users(:alice)
    name = signed(organizations(:acme))
    travel_to (OrganizationStreamChannel::SIGNED_FOR + 1.minute).from_now do
      subscribe signed_stream_name: name

      assert_predicate subscription, :rejected?
    end
  end
end
