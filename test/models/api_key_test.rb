require "test_helper"

# == Schema Information
#
# Table name: api_keys
#
#  id              :bigint           not null, primary key
#  last_used_at    :datetime
#  name            :string           not null
#  prefix          :string           not null
#  revoked_at      :datetime
#  scopes          :string           default(["search"]), not null, is an Array
#  token_digest    :string           not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  created_by_id   :bigint
#  organization_id :bigint           not null
#
# Indexes
#
#  index_api_keys_on_created_by_id                        (created_by_id)
#  index_api_keys_on_organization_id                      (organization_id)
#  index_api_keys_on_token_digest                         (token_digest) UNIQUE
#  index_api_keys_one_active_playground_per_organization  (organization_id) UNIQUE WHERE ((revoked_at IS NULL) AND (scopes = '{playground}'::character varying[]))
#
# Foreign Keys
#
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class ApiKeyTest < ActiveSupport::TestCase
  test "issue! returns the plaintext once and stores only its SHA-256 digest" do
    key = ApiKey.issue!(organization: organizations(:acme), name: "CI", created_by: users(:alice))

    assert_match(/\Ask_[1-9A-HJ-NP-Za-km-z]{8}[1-9A-HJ-NP-Za-km-z]{32}\z/, key.plaintext)
    assert_equal key.plaintext.first(11), key.prefix
    assert_equal Digest::SHA256.hexdigest(key.plaintext), key.token_digest
    assert_nil ApiKey.find(key.id).plaintext
    assert_equal [ "search" ], key.scopes
  end

  test "issue! and revoke! are audited" do
    key = ApiKey.issue!(organization: organizations(:acme), name: "CI", created_by: users(:alice))
    key.revoke!(actor: users(:bob))

    created, revoked = AuditEvent.where(subject: key).order(:id).to_a

    assert_equal "api_key.created", created.action
    assert_equal users(:alice), created.actor
    assert_equal organizations(:acme), created.organization
    assert_equal "api_key.revoked", revoked.action
    assert_equal users(:bob), revoked.actor
    assert_predicate key, :revoked?
  end

  test "revoking twice audits once" do
    key = api_keys(:acme)
    key.revoke!(actor: users(:alice))

    assert_no_difference "AuditEvent.count" do
      key.revoke!(actor: users(:alice))
    end
  end

  test "authenticate finds an active key by plaintext and ignores revoked and unknown ones" do
    assert_equal api_keys(:acme), ApiKey.authenticate(ApiKeyTestHelper::TOKENS[:acme])
    assert_nil ApiKey.authenticate(ApiKeyTestHelper::TOKENS[:acme_revoked])
    assert_nil ApiKey.authenticate("sk_unknown")
    assert_nil ApiKey.authenticate(nil)
    assert_nil ApiKey.authenticate("")
  end

  test "touch_last_used writes at most once per minute" do
    key = ApiKey.find(api_keys(:acme).id)

    key.touch_last_used
    first = key.reload.last_used_at

    assert_in_delta Time.current, first, 5
    ApiKey.find(key.id).touch_last_used

    assert_equal first, key.reload.last_used_at

    key.update_columns(last_used_at: 2.minutes.ago)
    ApiKey.find(key.id).touch_last_used

    assert_operator key.reload.last_used_at, :>, 1.minute.ago
  end

  test "validates name and known scopes" do
    key = organizations(:acme).api_keys.build(name: " ", scopes: [ "admin" ])

    assert_not key.valid?
    assert key.errors.added?(:name, :blank)
    assert key.errors.added?(:scopes, :inclusion)
  end

  test "allows? checks scopes" do
    assert api_keys(:acme).allows?(:search)
    assert_not api_keys(:acme_no_scope).allows?("search")
  end

  test "the digest is unique" do
    duplicate = organizations(:globex).api_keys.build(name: "dup", token_digest: api_keys(:acme).token_digest, prefix: "sk_x")

    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test "deleting the creating user keeps the key" do
    key = api_keys(:globex)
    users(:dave).memberships.delete_all
    users(:dave).delete

    assert_nil key.reload.created_by_id
  end

  test "the playground key is created once per organization and not audited" do
    organization = organizations(:acme)

    assert_no_difference -> { AuditEvent.count } do
      first = ApiKey.playground_for(organization)

      assert_equal first, ApiKey.playground_for(organization)
      assert_equal [ "playground" ], first.scopes
    end
  end

  test "a concurrent first use finds the key that won the race" do
    organization = organizations(:globex)
    winner = ApiKey.issue!(organization:, name: ApiKey::PLAYGROUND_NAME, scopes: [ "playground" ], audit: false)
    lookups = [ nil, winner ]

    with_class_method(ApiKey, :find_playground, ->(_organization) { lookups.shift }) do
      assert_equal winner, ApiKey.playground_for(organization)
    end
  end

  test "the database allows one active playground key per organization" do
    ApiKey.playground_for(organizations(:acme))

    assert_raises(ActiveRecord::RecordNotUnique) do
      ApiKey.issue!(organization: organizations(:acme), name: "Second", scopes: [ "playground" ])
    end
  end
end
