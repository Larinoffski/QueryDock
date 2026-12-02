# Audit history and sent invitations outlive the organization and the inviting user: their foreign
# keys null the reference instead of cascading. Added unvalidated, validated in the next migration.
class AddNullifyForeignKeys < ActiveRecord::Migration[8.1]
  def change
    remove_foreign_key :audit_events, :organizations
    add_foreign_key :audit_events, :organizations, on_delete: :nullify, validate: false

    change_column_null :invitations, :invited_by_id, true
    remove_foreign_key :invitations, column: :invited_by_id
    add_foreign_key :invitations, :users, column: :invited_by_id, on_delete: :nullify, validate: false
  end
end
