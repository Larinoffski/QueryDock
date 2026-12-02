class CreateInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :invitations do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }
      t.references :invited_by, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.string :email, null: false
      t.string :role, null: false, default: "member"
      t.datetime :accepted_at

      t.timestamps
    end
    add_index :invitations, %i[organization_id email], unique: true, where: "accepted_at IS NULL", name: "index_invitations_pending_on_organization_id_and_email"
  end
end
