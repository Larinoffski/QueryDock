require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:alice) }

  test "requires sign-in" do
    sign_out
    get edit_settings_path

    assert_redirected_to new_session_path
  end

  test "edit" do
    get edit_settings_path

    assert_response :success
    assert_select "select[name='user[locale]']"
  end

  test "update saves name and locale and audits it" do
    assert_difference -> { organizations(:acme).audit_events.where(action: "user.settings_updated").count }, 1 do
      patch settings_path, params: { user: { name: "Alice B", locale: "es" } }
    end

    assert_redirected_to edit_settings_path
    assert_equal "Alice B", users(:alice).reload.name
    assert_equal "es", users(:alice).locale
    assert_equal({ "name" => [ "Alice Owner", "Alice B" ], "locale" => [ nil, "es" ] }, AuditEvent.order(:id).last.metadata)
  end

  test "update with an unknown locale is rejected" do
    patch settings_path, params: { user: { name: "Alice", locale: "xx" } }

    assert_response :unprocessable_entity
    assert_nil users(:alice).reload.locale
  end

  test "the saved locale is used when there is no params locale" do
    users(:alice).update!(locale: "es")

    get edit_settings_path, headers: { "Accept-Language" => "en" }

    assert_select "html[lang=es]"

    get edit_settings_path(locale: "en")

    assert_select "html[lang=en]"
  end

  test "without a saved locale Accept-Language applies" do
    get edit_settings_path, headers: { "Accept-Language" => "es" }

    assert_select "html[lang=es]"
  end
end
