class CreateUsageReports < ActiveRecord::Migration[8.1]
  def change
    create_table :usage_reports do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :period, null: false
      t.bigint :reported_quantity, null: false, default: 0
      t.timestamps
      t.check_constraint "reported_quantity >= 0", name: "usage_reports_reported_quantity_non_negative"
    end
    add_index :usage_reports, %i[organization_id period], unique: true
  end
end
