class CreateAuditEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :audit_events do |t|
      t.references :organization, foreign_key: { on_delete: :cascade }, index: false
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :action, null: false
      t.references :subject, polymorphic: true
      t.jsonb :metadata, null: false, default: {}
      t.string :ip
      t.string :user_agent
      t.datetime :created_at, null: false
    end
    add_index :audit_events, %i[organization_id created_at]
  end
end
