class AddBillingToOrganizations < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_column :organizations, :stripe_customer_id, :string
    add_column :organizations, :stripe_subscription_id, :string
    add_column :organizations, :subscription_status, :string
    add_column :organizations, :current_period_end, :datetime
    add_column :organizations, :past_due_since, :datetime
    add_column :organizations, :billing_synced_at, :datetime
    add_index :organizations, :stripe_customer_id, unique: true, algorithm: :concurrently
  end
end
