require "test_helper"

# == Schema Information
#
# Table name: organizations
#
#  id                      :bigint           not null, primary key
#  country                 :string(2)
#  current_period_end      :datetime
#  invoice_synced_at       :datetime
#  name                    :string           not null
#  past_due_since          :datetime
#  plan                    :string           default("free"), not null
#  slug                    :string           not null
#  subscription_started_at :datetime
#  subscription_status     :string
#  subscription_synced_at  :datetime
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  stripe_customer_id      :string
#  stripe_subscription_id  :string
#
# Indexes
#
#  index_organizations_on_slug                (slug) UNIQUE
#  index_organizations_on_stripe_customer_id  (stripe_customer_id) UNIQUE
#
class OrganizationTest < ActiveSupport::TestCase
  test "generates a unique slug from the name" do
    assert_equal "my-company", Organization.create!(name: "My Company").slug
    assert_match(/\Amy-company-\h{6}\z/, Organization.create!(name: "My Company").slug)
  end

  test "falls back to a generic slug for names without letters" do
    assert_equal "org", Organization.create!(name: "!!!").slug
  end

  test "country is an optional two-letter uppercase code" do
    organization = organizations(:globex)
    organization.country = "es"

    assert_predicate organization, :valid?
    assert_equal "ES", organization.country

    organization.country = "ESP"

    assert_not organization.valid?

    organization.country = ""

    assert_predicate organization, :valid?
    assert_nil organization.country
  end

  test "requires a name" do
    assert_not Organization.new.valid?
  end

  test "plan defaults to free and its limits live in Organization::PLANS" do
    org = Organization.create!(name: "Fresh")

    assert_predicate org, :free?
    assert_equal 250, org.monthly_limit
    assert_predicate org, :hard_cap?
    assert_equal 10_000, organizations(:initech).monthly_limit
    assert_not organizations(:initech).hard_cap?
  end

  test "rejects an unknown plan" do
    assert_not Organization.new(name: "X", plan: "gold").valid?
  end
end
