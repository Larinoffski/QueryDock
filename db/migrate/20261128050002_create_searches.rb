class CreateSearches < ActiveRecord::Migration[8.1]
  def change
    create_table :searches do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :api_key, foreign_key: { on_delete: :nullify }
      t.string :engine
      t.string :q
      t.jsonb :params, null: false, default: {}
      t.string :status, null: false
      t.integer :http_status, null: false
      t.integer :duration_ms, null: false
      t.boolean :cached, null: false, default: false
      t.datetime :created_at, null: false
    end
    add_index :searches, %i[organization_id created_at]
  end
end
