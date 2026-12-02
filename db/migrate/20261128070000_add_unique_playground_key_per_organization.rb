# One active internal playground key per organization (ApiKey.playground_for).
class AddUniquePlaygroundKeyPerOrganization < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :api_keys, :organization_id, unique: true, where: "revoked_at IS NULL AND scopes = '{playground}'",
      name: "index_api_keys_one_active_playground_per_organization", algorithm: :concurrently
  end
end
