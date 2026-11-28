class AddBillingToOrganizations < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_column :organizations, :stripe_customer_id, :string
    add_column :organizations, :stripe_subscription_id, :string
    add_column :organizations, :subscription_status, :string
    add_column :organizations, :current_period_end, :datetime
    add_column :organizations, :past_due_since, :datetime
    # Watermarks: the Stripe `created` time of the last applied event of each class (out-of-order protection).
    add_column :organizations, :subscription_synced_at, :datetime
    add_column :organizations, :invoice_synced_at, :datetime
    add_column :organizations, :subscription_started_at, :datetime
    add_index :organizations, :stripe_customer_id, unique: true, algorithm: :concurrently
  end
end
