require "test_helper"

class Sso::LoginTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:acme)
    @connection = sso_connections(:acme)
    @member = User.create!(name: "Anna Acme", email_address: "anna@acme.test", password: SecureRandom.hex(16))
    @organization.memberships.create!(user: @member, role: :member)
  end

  def failed_reason
    AuditEvent.where(action: "sso.login_failed").order(:id).last&.metadata&.fetch("reason")
  end

  def assert_rejected(reason)
    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
    assert_equal reason, failed_reason
  end

  test "sign-in page links to SSO and the email form starts SP-initiated login" do
    get new_session_path

    assert_select "a[href=?]", new_sso_path

    flow = begin_sso("Anna@Acme.test")

    assert_response :success
    assert flow[:url].start_with?("https://idp.acme.test/sso?")
    assert_select "a", text: I18n.t("sso.sessions.create.continue")
  end

  test "unknown and unverified domains get no redirect" do
    @connection.update_columns(verified_at: nil)

    assert_nil begin_sso("anna@acme.test")
    assert_redirected_to new_sso_path(email_address: "anna@acme.test")
    assert_nil begin_sso("someone@unknown.test")
  end

  test "valid assertion signs a member in" do
    assert_difference -> { @member.sessions.count }, 1 do
      post_assertion(organization: @organization, email: @member.email_address)
    end

    assert_redirected_to dashboard_url
    assert cookies[:session_id]
    assert_equal [ "sso.login" ], AuditEvent.where(actor: @member).where("action LIKE 'sso.%'").pluck(:action)
  end

  test "an unsigned response is rejected" do
    post_assertion(organization: @organization, email: @member.email_address, sign: false)

    assert_rejected "invalid_response"
  end

  test "a response signed by another key is rejected" do
    post_assertion(organization: @organization, email: @member.email_address, key: SamlTestHelper::OTHER_KEY, certificate: SamlTestHelper::OTHER_CERTIFICATE)

    assert_rejected "invalid_response"
  end

  test "a tampered assertion is rejected" do
    flow = begin_sso(@member.email_address)
    raw = saml_response(email: @member.email_address, request_id: flow[:request_id], audience: sp_entity_id(@organization), destination: sp_acs_url(@organization))
    tampered = Base64.strict_encode64(Base64.decode64(raw).sub(@member.email_address, "boss@acme.test"))

    post sso_acs_path(@organization.slug), params: { SAMLResponse: tampered, RelayState: flow[:relay_state] }

    assert_rejected "invalid_response"
  end

  test "a wrong audience is rejected" do
    flow = begin_sso(@member.email_address)
    raw = saml_response(email: @member.email_address, request_id: flow[:request_id], audience: "https://other-sp.test/entity", destination: sp_acs_url(@organization))
    post sso_acs_path(@organization.slug), params: { SAMLResponse: raw, RelayState: flow[:relay_state] }

    assert_rejected "invalid_response"
  end

  test "a wrong destination is rejected" do
    flow = begin_sso(@member.email_address)
    raw = saml_response(email: @member.email_address, request_id: flow[:request_id], audience: sp_entity_id(@organization), destination: "https://evil.test/sso/acme/acs")
    post sso_acs_path(@organization.slug), params: { SAMLResponse: raw, RelayState: flow[:relay_state] }

    assert_rejected "invalid_response"
  end

  test "an expired assertion is rejected" do
    post_assertion(organization: @organization, email: @member.email_address, not_before: 20.minutes.ago, not_on_or_after: 10.minutes.ago)

    assert_rejected "invalid_response"
  end

  test "an assertion not valid yet is rejected" do
    post_assertion(organization: @organization, email: @member.email_address, not_before: 10.minutes.from_now, not_on_or_after: 20.minutes.from_now)

    assert_rejected "invalid_response"
  end

  test "InResponseTo must be the request that was sent" do
    post_assertion(organization: @organization, email: @member.email_address, in_response_to: "_someone_elses_request")

    assert_rejected "invalid_response"
  end

  test "an unknown or reused RelayState is rejected without an audit row" do
    flow = begin_sso(@member.email_address)

    assert_no_difference -> { AuditEvent.count } do
      post_assertion(organization: @organization, email: @member.email_address, flow:, relay_state: "unknown")
    end
    assert_redirected_to new_session_path

    post_assertion(organization: @organization, email: @member.email_address, flow:)

    assert_redirected_to dashboard_url

    assert_no_difference -> { AuditEvent.where(action: "sso.login_failed").count } do
      post_assertion(organization: @organization, email: @member.email_address, flow:)
    end
    assert_redirected_to new_session_path
  end

  test "junk RelayState and non-string parameters never reach the audit log" do
    assert_no_difference -> { AuditEvent.count } do
      post sso_acs_path(@organization.slug), params: { SAMLResponse: { a: "1" }, RelayState: { b: "2" } }
      post sso_acs_path(@organization.slug), params: { SAMLResponse: "x", RelayState: "x" * 500 }
      post sso_acs_path(@organization.slug)
    end
    assert_redirected_to new_session_path
  end

  test "a non-string SAMLResponse with a valid RelayState is a failed login" do
    flow = begin_sso(@member.email_address)
    post sso_acs_path(@organization.slug), params: { SAMLResponse: { a: "1" }, RelayState: flow[:relay_state] }

    assert_rejected "invalid_response"
  end

  test "a request started for another organization cannot be answered here" do
    flow = begin_sso("someone@globex.test")

    assert_no_difference -> { AuditEvent.where(action: "sso.login_failed").count } do
      post_assertion(organization: @organization, email: @member.email_address, flow:)
    end
    assert_redirected_to new_session_path
  end

  test "the response must come from the browser that started the flow (login CSRF)" do
    flow = begin_sso(@member.email_address)
    cookies.delete("sso_flow")
    post_assertion(organization: @organization, email: @member.email_address, flow:)

    assert_rejected "browser_mismatch"
  end

  test "a cookie from another flow does not match" do
    other = begin_sso("someone@acme.test")
    cookie = cookies["sso_flow"]
    flow = begin_sso(@member.email_address)
    cookies["sso_flow"] = cookie
    post_assertion(organization: @organization, email: @member.email_address, flow:)

    assert_rejected "browser_mismatch"
    assert other
  end

  test "the flow cookie is HttpOnly and SameSite Lax over plain HTTP" do
    post sso_path, params: { email_address: @member.email_address }

    cookie = response.headers["Set-Cookie"].to_s

    assert_match(/sso_flow=/, cookie)
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=lax/i, cookie)
  end

  test "over HTTPS the flow cookie is SameSite None and Secure" do
    https!
    post sso_path, params: { email_address: @member.email_address }, headers: { "X-Forwarded-Proto" => "https" }
    cookie = response.headers["Set-Cookie"].to_s.lines.find { |line| line.include?("sso_flow") }

    assert_match(/samesite=none/i, cookie)
    assert_match(/secure/i, cookie)
  end

  test "responses signed only on the Response are rejected: the assertion must be signed" do
    post_assertion(organization: @organization, email: @member.email_address, sign: :response)

    assert_rejected "invalid_response"
  end

  test "an IdP that signs only the assertion is accepted" do
    post_assertion(organization: @organization, email: @member.email_address, sign: :assertion)

    assert_redirected_to dashboard_url
  end

  test "SHA-1 signatures and digests are rejected" do
    post_assertion(organization: @organization, email: @member.email_address, signature_method: XMLSecurity::Document::RSA_SHA1)

    assert_rejected "weak_signature"

    post_assertion(organization: @organization, email: @member.email_address, digest_method: XMLSecurity::Document::SHA1)

    assert_equal "weak_signature", failed_reason
  end

  test "a failing JIT creation is a failed login, not a 500" do
    @connection.update!(jit_enabled: true)
    with_class_method(User, :create!, ->(*, **) { raise ActiveRecord::RecordNotUnique }) do
      post_assertion(organization: @organization, email: "race@acme.test")
    end

    assert_rejected "jit_failed"
  end

  # --- pre-hijack: a password account opened for an address nobody verified ---

  test "JIT secures an account that was registered before: password and sessions are gone" do
    attacker = User.create!(name: "Attacker", email_address: "victim@acme.test", password: "attacker-password-1")
    attacker_session = attacker.sessions.create!
    @connection.update!(jit_enabled: true)
    post_assertion(organization: @organization, email: "victim@acme.test")

    assert_redirected_to dashboard_url
    assert_not Session.exists?(attacker_session.id)
    assert_not attacker.reload.authenticate("attacker-password-1")
    assert_equal 1, attacker.sessions.count, "only the new SSO session is left"
    assert_equal %w[sso.account_secured sso.jit_provisioned sso.login], AuditEvent.where(subject: attacker).where("action LIKE 'sso.%'").order(:id).pluck(:action)
  end

  test "an existing member's first SSO login secures the account once" do
    attacker_session = @member.sessions.create!
    post_assertion(organization: @organization, email: @member.email_address)

    assert_not Session.exists?(attacker_session.id)
    assert_not @member.reload.authenticate("anything")
    assert_not_nil @organization.memberships.find_by!(user: @member).sso_linked_at

    @member.sessions.destroy_all
    reset!
    assert_no_difference -> { AuditEvent.where(action: "sso.account_secured").count } do
      post_assertion(organization: @organization, email: @member.email_address)
    end
    assert_redirected_to dashboard_url
  end

  test "a user created by JIT is not secured (nothing to hijack)" do
    @connection.update!(jit_enabled: true)

    assert_no_difference -> { AuditEvent.where(action: "sso.account_secured").count } do
      post_assertion(organization: @organization, email: "fresh@acme.test")
    end
  end

  test "the same assertion cannot be replayed with a new request" do
    assertion_id = "_replayed"
    post_assertion(organization: @organization, email: @member.email_address, assertion_id:)

    assert_redirected_to dashboard_url
    reset!
    post_assertion(organization: @organization, email: @member.email_address, assertion_id:)

    assert_rejected "replay"
  end

  test "an email of another domain is rejected even when the IdP signed it" do
    outsider = User.create!(name: "Mallory", email_address: "mallory@example.com", password: SecureRandom.hex(16))
    @organization.memberships.create!(user: outsider, role: :owner)
    flow = begin_sso("anna@acme.test")
    post_assertion(organization: @organization, email: outsider.email_address, flow:)

    assert_rejected "domain_mismatch"
  end

  test "a lookalike domain is rejected" do
    post_assertion(organization: @organization, email: "anna@evil-acme.test", flow: begin_sso("anna@acme.test"))

    assert_rejected "domain_mismatch"
  end

  test "an unverified connection does not sign anyone in" do
    flow = begin_sso(@member.email_address)
    @connection.update_columns(verified_at: nil)
    post_assertion(organization: @organization, email: @member.email_address, flow:)

    assert_rejected "not_ready"
  end

  test "a person without membership is refused when JIT is off" do
    flow = begin_sso("newbie@acme.test")
    post_assertion(organization: @organization, email: "newbie@acme.test", flow:)

    assert_rejected "not_a_member"
    assert_nil User.find_by(email_address: "newbie@acme.test")
  end

  test "JIT creates the user and membership with the default role" do
    @connection.update!(jit_enabled: true, new_member_role: "admin")

    assert_difference -> { @organization.memberships.count }, 1 do
      post_assertion(organization: @organization, email: "newbie@acme.test", attributes: { firstName: "New", lastName: "Hire" })
    end

    user = User.find_by!(email_address: "newbie@acme.test")

    assert_equal "New Hire", user.name
    assert_equal "admin", @organization.memberships.find_by!(user:).role
    assert_redirected_to dashboard_url
    assert_equal %w[sso.jit_provisioned sso.login], AuditEvent.where(subject: user).where("action LIKE 'sso.%'").order(:id).pluck(:action)
  end

  test "JIT adds an existing user of the domain and keeps their name" do
    existing = User.create!(name: "Pat", email_address: "pat@acme.test", password: "password1234")
    @connection.update!(jit_enabled: true)
    post_assertion(organization: @organization, email: "pat@acme.test")

    assert_equal "member", @organization.memberships.find_by!(user: existing).role
    assert_equal "Pat", existing.reload.name
  end

  test "a deactivated member cannot sign in even with JIT" do
    @connection.update!(jit_enabled: true)
    @organization.all_memberships.find_by!(user: @member).deactivate!
    post_assertion(organization: @organization, email: @member.email_address)

    assert_rejected "deactivated"
  end

  test "an unknown organization slug redirects to sign-in" do
    post sso_acs_path("nope"), params: { SAMLResponse: "x", RelayState: "y" }

    assert_redirected_to new_session_path
  end

  test "garbage in the SAMLResponse is rejected" do
    flow = begin_sso(@member.email_address)
    post sso_acs_path(@organization.slug), params: { SAMLResponse: "!!not base64 xml!!", RelayState: flow[:relay_state] }

    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
  end

  test "SP metadata is public and names the ACS URL" do
    get sso_metadata_path(@organization.slug)

    assert_response :success
    assert_includes response.body, sp_acs_url(@organization)
    assert_includes response.body, sp_entity_id(@organization)
  end
end
