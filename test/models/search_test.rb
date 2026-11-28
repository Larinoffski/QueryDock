require "test_helper"

# == Schema Information
#
# Table name: searches
#
#  id              :bigint           not null, primary key
#  cached          :boolean          default(FALSE), not null
#  duration_ms     :integer          not null
#  engine          :string
#  http_status     :integer          not null
#  params          :jsonb            not null
#  q               :string
#  status          :string           not null
#  created_at      :datetime         not null
#  api_key_id      :bigint
#  organization_id :bigint           not null
#
# Indexes
#
#  index_searches_on_api_key_id                      (api_key_id)
#  index_searches_on_organization_id_and_created_at  (organization_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (api_key_id => api_keys.id) ON DELETE => nullify
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class SearchTest < ActiveSupport::TestCase
  def log(**overrides)
    Search.log(organizations(:acme), **{ api_key: api_keys(:acme), engine: "google", q: "coffee", params: { "page" => "2" },
                                          status: "success", http_status: 200, duration_ms: 3, cached: false }.merge(overrides))
  end

  test "log stores a bounded, NUL-free copy of the input" do
    search = log(q: "a\0#{"b" * 600}", engine: "e" * 40, params: { "country" => "u\0s" })

    assert_equal 512, search.q.length
    assert_not_includes search.q, "\0"
    assert_equal 32, search.engine.length
    assert_equal({ "country" => "us" }, search.params)
  end

  test "log reports and swallows failures instead of raising" do
    reported = []
    subscriber = Class.new { define_method(:report) { |error, **| reported << error } }.new
    Rails.error.subscribe(subscriber)

    assert_nil log(status: nil)
    assert_equal 1, reported.size
  ensure
    Rails.error.unsubscribe(subscriber)
  end
end
