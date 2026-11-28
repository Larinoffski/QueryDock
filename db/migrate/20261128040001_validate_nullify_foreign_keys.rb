class ValidateNullifyForeignKeys < ActiveRecord::Migration[8.1]
  def change
    validate_foreign_key :audit_events, :organizations
    validate_foreign_key :invitations, column: :invited_by_id
  end
end
