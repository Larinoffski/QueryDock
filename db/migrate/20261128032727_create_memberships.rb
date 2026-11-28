class CreateMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :memberships do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }
      t.string :role, null: false, default: "member"

      t.timestamps
    end
    add_index :memberships, %i[user_id organization_id], unique: true
  end
end
