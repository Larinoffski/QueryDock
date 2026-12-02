class CreateStripeEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :stripe_events do |t|
      t.string :stripe_event_id, null: false
      t.string :event_type, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :received_at, null: false
      t.datetime :processed_at
      t.text :error
      t.references :organization, foreign_key: { on_delete: :nullify }
      t.timestamps
    end
    add_index :stripe_events, :stripe_event_id, unique: true
  end
end
