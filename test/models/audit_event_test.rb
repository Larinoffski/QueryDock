require "test_helper"

# == Schema Information
#
# Table name: audit_events
#
#  id              :bigint           not null, primary key
#  action          :string           not null
#  ip              :string
#  metadata        :jsonb            not null
#  subject_type    :string
#  user_agent      :string
#  created_at      :datetime         not null
#  actor_id        :bigint
#  organization_id :bigint
#  subject_id      :bigint
#
# Indexes
#
#  index_audit_events_on_actor_id                        (actor_id)
#  index_audit_events_on_organization_id_and_created_at  (organization_id,created_at)
#  index_audit_events_on_subject                         (subject_type,subject_id)
#
# Foreign Keys
#
#  fk_rails_...  (actor_id => users.id) ON DELETE => nullify
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => nullify
#
class AuditEventTest < ActiveSupport::TestCase
  test "record takes organization, actor and origin from Current" do
    Current.organization = organizations(:acme)
    Current.session = users(:alice).sessions.create!
    Current.ip_address = "203.0.113.7"
    Current.user_agent = "TestAgent"

    event = AuditEvent.record("membership.removed", subject: memberships(:carol_acme), metadata: { email: "carol@example.com" })

    assert_equal organizations(:acme), event.organization
    assert_equal users(:alice), event.actor
    assert_equal memberships(:carol_acme), event.subject
    assert_equal({ "email" => "carol@example.com" }, event.reload.metadata)
    assert_equal "203.0.113.7", event.ip
    assert_equal "TestAgent", event.user_agent
  end

  test "works without Current (system actions)" do
    event = AuditEvent.record("system.task", organization: nil)

    assert_nil event.actor
    assert_nil event.organization
  end

  test "is append-only" do
    event = AuditEvent.record("user.signed_in")

    assert_raises(ActiveRecord::ReadOnlyRecord) { event.update!(action: "other") }
    assert_raises(ActiveRecord::ReadOnlyRecord) { event.destroy }
    assert AuditEvent.exists?(event.id)
  end

  test "requires an action" do
    assert_not AuditEvent.new.valid?
  end

  test "the database refuses update_all and delete_all" do
    AuditEvent.record("user.signed_in")

    assert_raises(ActiveRecord::StatementInvalid) { AuditEvent.transaction(requires_new: true) { AuditEvent.update_all(action: "x") } }
    assert_raises(ActiveRecord::StatementInvalid) { AuditEvent.transaction(requires_new: true) { AuditEvent.delete_all } }
    assert_raises(ActiveRecord::StatementInvalid) { AuditEvent.transaction(requires_new: true) { AuditEvent.update_all(metadata: { a: 1 }) } }
    assert_operator AuditEvent.count, :>=, 1
  end

  test "deleting an organization keeps its events with the reference nulled" do
    organization = Organization.create!(name: "Doomed")
    event = AuditEvent.record("organization.created", subject: organization, organization: organization, actor: users(:alice))

    organization.destroy!

    assert_nil event.reload.organization_id
    assert_equal "organization.created", event.action
    assert_equal users(:alice), event.actor
  end

  test "deleting the actor keeps the event" do
    user = User.create!(name: "Temp", email_address: "temp@example.com", password: "password1234")
    event = AuditEvent.record("user.signed_in", subject: user, organization: nil, actor: user)

    user.destroy!

    assert_nil event.reload.actor_id
  end
end
