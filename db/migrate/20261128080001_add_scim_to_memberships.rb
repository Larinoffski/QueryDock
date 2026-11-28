# SCIM keeps the identity provider's id of the user and can deactivate a membership without deleting it.
class AddScimToMemberships < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_column :memberships, :scim_external_id, :string
    add_column :memberships, :deactivated_at, :datetime
    # Set when the account was first linked to the organization's identity provider (ADR 0036).
    add_column :memberships, :sso_linked_at, :datetime
    add_index :memberships, %i[organization_id scim_external_id], unique: true, where: "scim_external_id IS NOT NULL",
      name: "index_memberships_on_organization_id_and_scim_external_id", algorithm: :concurrently
  end
end
