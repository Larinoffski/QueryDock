# Append-only log: records are read-only once created and are never updated or deleted by the app.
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
class AuditEvent < ApplicationRecord
  belongs_to :organization, optional: true
  belongs_to :actor, class_name: "User", optional: true
  belongs_to :subject, polymorphic: true, optional: true

  validates :action, presence: true

  # AuditEvent.record("membership.removed", subject: membership, metadata: { email: "a@b.c" })
  # Organization, actor, ip and user agent come from Current unless given.
  def self.record(action, subject: nil, metadata: {}, organization: Current.organization, actor: Current.user)
    create!(action:, subject:, metadata:, organization:, actor:, ip: Current.ip_address, user_agent: Current.user_agent)
  end

  def readonly?
    persisted? || super
  end
end
