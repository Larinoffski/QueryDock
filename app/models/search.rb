# One row per authenticated search API request, for the dashboard and the playground.
# == Schema Information
#
# Table name: searches
#
#  id              :bigint           not null, primary key
#  cached          :boolean          default(FALSE), not null
#  duration_ms     :integer          not null
#  engine          :string
#  http_status     :integer          not null
#  params          :jsonb            not null
#  q               :string
#  status          :string           not null
#  created_at      :datetime         not null
#  api_key_id      :bigint
#  organization_id :bigint           not null
#
# Indexes
#
#  index_searches_on_api_key_id                      (api_key_id)
#  index_searches_on_organization_id_and_created_at  (organization_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (api_key_id => api_keys.id) ON DELETE => nullify
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class Search < ApplicationRecord
  belongs_to :organization
  belongs_to :api_key, optional: true

  validates :status, :http_status, :duration_ms, presence: true

  scope :served, -> { where(status: "success") }
  scope :latest, ->(count = 10) { order(id: :desc).limit(count) }

  # A served search updates the organization's live dashboard (throttled, ADR 0033).
  after_create_commit :refresh_dashboard, if: -> { status == "success" }

  private
    def refresh_dashboard
      DashboardRefreshJob.enqueue_throttled(organization_id)
    end
end
