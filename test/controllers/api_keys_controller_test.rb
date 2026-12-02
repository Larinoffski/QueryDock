require "test_helper"

class ApiKeysControllerTest < ActionDispatch::IntegrationTest
  test "requires sign in" do
    get api_keys_path

    assert_redirected_to new_session_path
  end

  test "members see the keys of their organization read-only" do
    sign_in_as users(:carol)

    get api_keys_path

    assert_response :success
    assert_select "#api_keys tr", 3
    assert_select "#api_keys", text: /Globex key/, count: 0
    assert_select "a", text: "Create API key", count: 0
    assert_select "button", text: "Revoke", count: 0
    assert_select "p", /Only owners and admins/
  end

  test "owners see create and revoke" do
    sign_in_as users(:alice)

    get api_keys_path

    assert_select "a", text: "Create API key"
    assert_select "#api_keys button", text: "Revoke", count: 2
    assert_select "#api_keys", text: /Alice Owner/
  end

  test "members cannot open the form, create or revoke" do
    sign_in_as users(:carol)

    get new_api_key_path

    assert_response :forbidden

    assert_no_difference -> { ApiKey.count } do
      post api_keys_path, params: { api_key: { name: "Nope" } }
    end
    assert_response :forbidden

    delete api_key_path(api_keys(:acme))

    assert_response :forbidden
    assert_not api_keys(:acme).reload.revoked?
  end

  test "an admin creates a key and the plaintext is shown once, in the answer only" do
    sign_in_as users(:bob)

    assert_difference -> { organizations(:acme).api_keys.count } do
      post api_keys_path, params: { api_key: { name: "CI" } }, as: :turbo_stream
    end

    key = ApiKey.order(:id).last
    plaintext = css_select("#new-api-key-secret").first["value"]

    assert_response :success
    assert_equal key, ApiKey.authenticate(plaintext)
    assert_equal [ users(:bob), "CI" ], [ key.created_by, key.name ]
    assert_select "turbo-stream[action=prepend][target=api_keys]"
    assert_equal "api_key.created", AuditEvent.where(organization: organizations(:acme)).order(:id).last.action

    get api_keys_path

    assert_not_includes response.body, plaintext
  end

  test "a blank name re-renders the form in the frame" do
    sign_in_as users(:alice)

    assert_no_difference -> { ApiKey.count } do
      post api_keys_path, params: { api_key: { name: " " } }
    end

    assert_response :unprocessable_entity
    assert_select "turbo-frame#new_api_key form"
  end

  test "the new form is a Turbo Frame" do
    sign_in_as users(:alice)

    get new_api_key_path, headers: { "Turbo-Frame" => "new_api_key" }

    assert_select "turbo-frame#new_api_key input[name='api_key[name]']"
  end

  test "revoking marks the key revoked, audits it and updates the row" do
    sign_in_as users(:alice)

    delete api_key_path(api_keys(:acme)), as: :turbo_stream

    assert_response :success
    assert_predicate api_keys(:acme).reload, :revoked?
    assert_select "turbo-stream[action=replace][target=?]", "api_key_#{api_keys(:acme).id}"
    assert_equal "api_key.revoked", AuditEvent.where(organization: organizations(:acme)).order(:id).last.action
  end

  test "html revoke redirects with a notice" do
    sign_in_as users(:alice)

    delete api_key_path(api_keys(:acme))

    assert_redirected_to api_keys_path
  end

  test "another organization's key cannot be revoked" do
    sign_in_as users(:alice)

    delete api_key_path(api_keys(:globex))

    assert_response :not_found
    assert_not api_keys(:globex).reload.revoked?
  end

  test "the internal playground key is not listed" do
    ApiKey.playground_for(organizations(:acme))
    sign_in_as users(:alice)

    get api_keys_path

    assert_select "#api_keys", text: /Playground/, count: 0
  end

  test "html create falls back to a redirect" do
    sign_in_as users(:alice)

    post api_keys_path, params: { api_key: { name: "Plain" } }

    assert_redirected_to api_keys_path
  end

  test "the answer with the plaintext is not cacheable and the page opts out of Turbo's cache" do
    sign_in_as users(:alice)

    post api_keys_path, params: { api_key: { name: "CI" } }, as: :turbo_stream

    assert_equal "no-store", response.headers["Cache-Control"]

    get api_keys_path

    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end
end
