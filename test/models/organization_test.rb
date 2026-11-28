require "test_helper"

# == Schema Information
#
# Table name: organizations
#
#  id         :bigint           not null, primary key
#  country    :string(2)
#  name       :string           not null
#  slug       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_organizations_on_slug  (slug) UNIQUE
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
end
