# Single sign-on and SCIM settings of one organization (ADR 0035, 0036, 0038).
class CreateSsoConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :sso_connections do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :email_domain, null: false
      t.datetime :verified_at
      t.string :idp_metadata_url, null: false
      t.string :idp_entity_id
      t.string :idp_sso_url
      t.text :idp_certificates, array: true, null: false, default: []
      t.datetime :idp_metadata_fetched_at
      t.boolean :enforce_sso, null: false, default: false
      t.boolean :jit_enabled, null: false, default: false
      t.string :new_member_role, null: false, default: "member"
      t.string :scim_token_digest
      t.string :scim_token_prefix
      t.datetime :scim_token_generated_at
      t.timestamps
    end
    add_index :sso_connections, :email_domain, unique: true
    add_index :sso_connections, :scim_token_digest, unique: true
  end
end
