require "test_helper"

class SsoConnectionsControllerTest < ActionDispatch::IntegrationTest
  include SamlTestHelper

  setup do
    @owner = users(:alice)
    @admin = users(:bob)
    @connection = sso_connections(:acme)
  end

  test "members cannot open the page" do
    sign_in_as users(:carol)
    get sso_connection_path

    assert_response :forbidden
    patch sso_connection_path, params: { sso_connection: { enforce_sso: "1" } }

    assert_response :forbidden
  end

  test "signed-out visitors are sent to sign in" do
    get sso_connection_path

    assert_redirected_to new_session_path
  end

  test "an admin sees the connection, the SP values and the SCIM section" do
    sign_in_as @admin
    get sso_connection_path

    assert_response :success
    assert_select "input[value=?]", "acme.test"
    assert_select "input#sp-entity-id[value=?]", sso_metadata_url("acme")
    assert_select "input#sp-acs-url[value=?]", sso_acs_url("acme")
    assert_select "input#scim-base-url[value=?]", "http://www.example.com/scim/v2"
    assert_select "[data-controller=clipboard]", minimum: 4
    assert_select "form[action=?]", verify_domain_sso_connection_path, count: 0
  end

  test "the page links to a test sign-in and the sidebar links to the page" do
    sign_in_as @admin
    get sso_connection_path

    assert_select "a[href=?]", new_sso_path(email_address: "user@acme.test"), text: I18n.t("sso_connections.show.test_sign_in")
    assert_select "nav a[href=?]", sso_connection_path
  end

  test "an organization without a connection gets the empty form and no setup sections" do
    sign_in_as users(:dave)
    organizations(:globex).sso_connection.destroy
    get sso_connection_path

    assert_response :success
    assert_select "section", count: 0
  end

  test "the page is translated" do
    sign_in_as @admin
    get sso_connection_path(locale: "es")

    assert_select "h1", "Inicio de sesión único"
  end

  test "creating a connection saves it unverified and fetches the metadata" do
    sign_in_as users(:dave)
    organizations(:globex).sso_connection.destroy
    stub_request(:get, "https://idp.globex.test/new-metadata").to_return(body: idp_metadata_xml)

    assert_difference -> { SsoConnection.count }, 1 do
      patch sso_connection_path, params: { sso_connection: { email_domain: "globex.test", idp_metadata_url: "https://idp.globex.test/new-metadata", jit_enabled: "1", new_member_role: "admin" } }
    end

    assert_redirected_to sso_connection_path
    connection = organizations(:globex).reload.sso_connection

    assert_not_predicate connection, :verified?
    assert_equal IDP_ENTITY_ID, connection.idp_entity_id
    assert_predicate connection, :jit_enabled?
    assert_equal %w[sso.connection_created sso.metadata_refreshed], AuditEvent.where(organization: organizations(:globex)).order(:id).last(2).map(&:action)
  end

  test "a metadata failure still saves the connection and says why" do
    sign_in_as users(:dave)
    organizations(:globex).sso_connection.destroy
    stub_request(:get, "https://idp.globex.test/m").to_return(status: 404)
    patch sso_connection_path, params: { sso_connection: { email_domain: "globex.test", idp_metadata_url: "https://idp.globex.test/m" } }

    assert_redirected_to sso_connection_path
    assert_includes flash[:alert], "404"
    assert_empty organizations(:globex).reload.sso_connection.idp_certificates
  end

  test "updating policy fields audits the changes" do
    sign_in_as @admin

    assert_difference -> { AuditEvent.where(action: "sso.connection_updated").count }, 1 do
      patch sso_connection_path, params: { sso_connection: { enforce_sso: "1", jit_enabled: "1", new_member_role: "admin" } }
    end

    assert_redirected_to sso_connection_path
    assert_predicate @connection.reload, :enforce_sso?
    assert_equal "admin", @connection.new_member_role
    assert_equal({ "enforce_sso" => [ false, true ], "jit_enabled" => [ false, true ], "new_member_role" => [ "member", "admin" ] }, AuditEvent.where(action: "sso.connection_updated").last.metadata)
  end

  test "invalid input re-renders the form" do
    sign_in_as @admin
    patch sso_connection_path, params: { sso_connection: { email_domain: "not a domain", new_member_role: "owner" } }

    assert_response :unprocessable_entity
    assert_select "[role=alert]"
    assert_equal "acme.test", @connection.reload.email_domain
  end

  test "the domain cannot be taken over by another organization" do
    sign_in_as users(:dave)
    patch sso_connection_path, params: { sso_connection: { email_domain: "acme.test" } }

    assert_response :unprocessable_entity
    assert_equal "globex.test", organizations(:globex).sso_connection.reload.email_domain
  end

  test "an organization cannot edit another organization's connection" do
    sign_in_as users(:dave)
    stub_request(:get, "https://evil.test/metadata").to_return(status: 404)
    patch sso_connection_path, params: { sso_connection: { idp_metadata_url: "https://evil.test/metadata", jit_enabled: "1" } }

    assert_equal "https://evil.test/metadata", organizations(:globex).sso_connection.reload.idp_metadata_url

    assert_equal "https://idp.acme.test/metadata", @connection.reload.idp_metadata_url
    assert_not @connection.jit_enabled?
  end

  test "refresh metadata fetches again" do
    sign_in_as @admin
    stub_request(:get, @connection.idp_metadata_url).to_return(body: idp_metadata_xml(certificate: SamlTestHelper.other_certificate_base64))
    post refresh_metadata_sso_connection_path

    assert_redirected_to sso_connection_path
    assert_equal [ SamlTestHelper.other_certificate_base64 ], @connection.reload.idp_certificates
    assert_equal "sso.metadata_refreshed", AuditEvent.last.action
  end

  test "refresh without a saved connection asks to save first" do
    sign_in_as users(:dave)
    organizations(:globex).sso_connection.destroy
    post refresh_metadata_sso_connection_path

    assert_redirected_to sso_connection_path
    assert_equal I18n.t("sso_connections.save_first"), flash[:alert]
  end

  test "only platform staff verify a domain" do
    @connection.update_columns(verified_at: nil)
    sign_in_as @owner
    post verify_domain_sso_connection_path

    assert_response :forbidden
    assert_not_predicate @connection.reload, :verified?

    staff = users(:staff)
    organizations(:acme).memberships.create!(user: staff, role: :admin)
    sign_out
    sign_in_as staff
    get sso_connection_path

    assert_select "form[action=?]", verify_domain_sso_connection_path
    post verify_domain_sso_connection_path

    assert_redirected_to sso_connection_path
    assert_predicate @connection.reload, :verified?
    assert_equal "sso.domain_verified", AuditEvent.last.action
  end

  test "generating a SCIM token reveals it once and never caches the response" do
    @connection.update_columns(scim_token_digest: nil, scim_token_prefix: nil, scim_token_generated_at: nil)
    sign_in_as @admin
    post scim_token_sso_connection_path

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    token = css_select("input#scim-token").first["value"]

    assert_equal @connection, SsoConnection.authenticate_scim(token)

    get sso_connection_path

    assert_select "input#scim-token", count: 0
    assert_includes response.body, token.first(SsoConnection::Scim::PREFIX_LENGTH)
    assert_not_includes response.body, token
  end

  test "rotating replaces the token" do
    sign_in_as @admin
    post scim_token_sso_connection_path
    token = css_select("input#scim-token").first["value"]

    assert_nil SsoConnection.authenticate_scim("scim_acme_token")
    assert_equal @connection, SsoConnection.authenticate_scim(token)
  end
end
