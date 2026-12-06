require "test_helper"

class SensitivePathTest < ActiveSupport::TestCase
  test "filters invitation and password reset tokens" do
    assert_equal "/invitations/[FILTERED]", SensitivePath.filter("/invitations/abc--def")
    assert_equal "/passwords/[FILTERED]/edit", SensitivePath.filter("/passwords/abc.def/edit")
    assert_equal "/passwords/[FILTERED]", SensitivePath.filter("/passwords/abc.def")
  end

  test "filters sensitive query parameters and keeps the others" do
    filtered = SensitivePath.filter("/registration/new?invitation_token=secret&page=2")

    assert_includes filtered, "invitation_token=%5BFILTERED%5D"
    assert_includes filtered, "page=2"
    assert_not_includes filtered, "secret"
  end

  test "filters the api_key query parameter of the search API" do
    filtered = SensitivePath.filter("/api/v1/search?page=2&api_key=sk_secret123")

    assert_includes filtered, "api_key=%5BFILTERED%5D"
    assert_includes filtered, "page=2"
    assert_not_includes filtered, "sk_secret123"
  end

  test "leaves other paths alone" do
    assert_equal "/members", SensitivePath.filter("/members")
    assert_equal "/invitations", SensitivePath.filter("/invitations")
  end

  test "the lograge options log the filtered path" do
    event = Struct.new(:payload).new({ path: "/invitations/secret-token", request_id: "x", params: { "controller" => "c", "action" => "a" } })

    options = Rails.application.config.lograge.custom_options.call(event)

    assert_equal "/invitations/[FILTERED]", options[:path]
  end
end
