require "test_helper"

class Scim::UsersTest < ActionDispatch::IntegrationTest
  USER_SCHEMA = "urn:ietf:params:scim:schemas:core:2.0:User".freeze
  PATCH_SCHEMA = "urn:ietf:params:scim:api:messages:2.0:PatchOp".freeze

  setup do
    @organization = organizations(:acme)
    @connection = sso_connections(:acme)
    @member = User.create!(name: "Anna Acme", email_address: "anna@acme.test", password: SecureRandom.hex(16))
    @membership = @organization.memberships.create!(user: @member, role: :member, scim_external_id: "idp-anna")
  end

  def scim_headers(token = "scim_acme_token")
    { "Authorization" => "Bearer #{token}", "Content-Type" => "application/scim+json", "Accept" => "application/scim+json" }
  end

  def scim(method, path, body = nil, token: "scim_acme_token")
    process method, "/scim/v2#{path}", params: body&.to_json, headers: scim_headers(token)
    response.body.present? ? JSON.parse(response.body) : nil
  end

  def patch_user(membership, operations)
    scim(:patch, "/Users/#{membership.id}", { schemas: [ PATCH_SCHEMA ], Operations: operations })
  end

  def new_user(**attributes)
    { schemas: [ USER_SCHEMA ], userName: "new@acme.test", externalId: "idp-new", name: { givenName: "New", familyName: "Hire" }, active: true }.merge(attributes)
  end

  # --- authentication and tenancy ---

  test "requests need a valid bearer token" do
    scim(:get, "/Users", token: "nope")

    assert_response :unauthorized
    assert_equal "Bearer", response.headers["WWW-Authenticate"]

    get "/scim/v2/Users"

    assert_response :unauthorized
  end

  test "errors use the SCIM error schema and media type" do
    body = scim(:get, "/Users/0")

    assert_response :not_found
    assert_equal [ "urn:ietf:params:scim:api:messages:2.0:Error" ], body["schemas"]
    assert_equal "404", body["status"]
    assert_match "application/scim+json", response.media_type
  end

  test "a token of an organization with an unverified domain is refused" do
    @connection.update_columns(verified_at: nil)
    scim(:get, "/Users")

    assert_response :forbidden
  end

  test "rotating the token ends the old one at once" do
    plaintext = @connection.rotate_scim_token!

    scim(:get, "/Users")

    assert_response :unauthorized

    scim(:get, "/Users", token: plaintext)

    assert_response :success
    assert_equal "sso.scim_token_rotated", AuditEvent.where(organization: @organization).order(:id).last.action
    assert_not_includes AuditEvent.last.metadata.to_s, plaintext
  end

  test "one organization's token never reaches another organization" do
    dave_membership = organizations(:globex).memberships.find_by!(user: users(:dave))

    body = scim(:get, "/Users")

    assert_not_includes body["Resources"].pluck("userName"), "dave@example.com"

    scim(:get, "/Users/#{dave_membership.id}")

    assert_response :not_found

    patch_user(dave_membership, [ { op: "replace", path: "active", value: false } ])

    assert_response :not_found

    scim(:delete, "/Users/#{dave_membership.id}")

    assert_response :not_found
    assert_nil dave_membership.reload.deactivated_at

    scim(:post, "/Users", new_user(userName: "someone@globex.test"))

    assert_response :bad_request
    assert_nil User.find_by(email_address: "someone@globex.test")

    scim(:get, "/Users", token: "scim_globex_token")

    assert_equal [ "dave@example.com" ], JSON.parse(response.body)["Resources"].pluck("userName")
  end

  # --- reading ---

  test "list returns a ListResponse with all members" do
    body = scim(:get, "/Users")

    assert_response :success
    assert_equal [ "urn:ietf:params:scim:api:messages:2.0:ListResponse" ], body["schemas"]
    assert_equal 4, body["totalResults"]
    assert_equal 1, body["startIndex"]
    assert_equal 4, body["Resources"].size
  end

  test "list filters by userName, case-insensitively" do
    body = scim(:get, "/Users?filter=#{CGI.escape('userName eq "Anna@ACME.test"')}")

    assert_equal 1, body["totalResults"]
    assert_equal @membership.id.to_s, body["Resources"].first["id"]
    assert_equal "idp-anna", body["Resources"].first["externalId"]

    assert_equal 0, scim(:get, "/Users?filter=#{CGI.escape('userName eq "nobody@acme.test"')}")["totalResults"]
  end

  test "list filters by externalId" do
    body = scim(:get, "/Users?filter=#{CGI.escape('externalId eq "idp-anna"')}")

    assert_equal [ "anna@acme.test" ], body["Resources"].pluck("userName")
  end

  test "an unsupported filter is an invalidFilter error" do
    body = scim(:get, "/Users?filter=#{CGI.escape('name.givenName co "A"')}")

    assert_response :bad_request
    assert_equal "invalidFilter", body["scimType"]
  end

  test "list paginates with startIndex and count" do
    first = scim(:get, "/Users?startIndex=1&count=2")
    second = scim(:get, "/Users?startIndex=3&count=2")

    assert_equal [ 4, 2, 2 ], [ first["totalResults"], first["itemsPerPage"], second["itemsPerPage"] ]
    assert_equal 3, second["startIndex"]
    assert_equal 4, (first["Resources"] + second["Resources"]).pluck("id").uniq.size
    assert_equal 0, scim(:get, "/Users?count=0")["itemsPerPage"]
  end

  test "show returns the user resource" do
    body = scim(:get, "/Users/#{@membership.id}")

    assert_response :success
    assert_equal [ USER_SCHEMA ], body["schemas"]
    assert_equal({ "userName" => "anna@acme.test", "active" => true, "displayName" => "Anna Acme", "emails" => [ { "value" => "anna@acme.test", "type" => "work", "primary" => true } ] },
      body.slice("userName", "active", "displayName", "emails"))
    assert_equal "User", body.dig("meta", "resourceType")
    assert_equal "http://www.example.com/scim/v2/Users/#{@membership.id}", body.dig("meta", "location")
  end

  test "discovery documents" do
    %w[ServiceProviderConfig ResourceTypes Schemas].each do |name|
      body = scim(:get, "/#{name}")

      assert_response :success, name
      assert_predicate body["schemas"], :present?
    end
    assert scim(:get, "/ServiceProviderConfig").dig("patch", "supported")
  end

  # --- create ---

  test "create makes the user without a usable password and the membership" do
    assert_difference -> { @organization.memberships.count }, 1 do
      scim(:post, "/Users", new_user)
    end

    assert_response :created
    user = User.find_by!(email_address: "new@acme.test")
    membership = @organization.memberships.find_by!(user:)

    assert_equal "New Hire", user.name
    assert_equal [ "idp-new", "member" ], [ membership.scim_external_id, membership.role ]
    assert_nil User.authenticate_by(email_address: "new@acme.test", password: "")
  end

  test "create audits with the actor SCIM" do
    scim(:post, "/Users", new_user)
    event = AuditEvent.where(action: "scim.user_created").last

    assert_equal "SCIM", event.metadata["actor"]
    assert_nil event.actor
    assert_equal @organization, event.organization
  end

  test "create uses the connection's role for new members" do
    @connection.update!(new_member_role: "admin")
    scim(:post, "/Users", new_user)

    assert_equal "admin", @organization.memberships.find_by!(user: User.find_by!(email_address: "new@acme.test")).role
  end

  test "create attaches an existing user of the domain and secures the account (pre-hijack)" do
    existing = User.create!(name: "Pat", email_address: "pat@acme.test", password: "password1234")
    attacker_session = existing.sessions.create!
    scim(:post, "/Users", new_user(userName: "pat@acme.test", externalId: nil))

    assert_response :created
    assert @organization.memberships.exists?(user: existing)
    assert_not existing.reload.authenticate("password1234")
    assert_not Session.exists?(attacker_session.id)
    assert_equal "sso.account_secured", AuditEvent.where(subject: existing).order(:id).first.action
    assert_not_nil @organization.memberships.find_by!(user: existing).sso_linked_at
  end

  test "a user created by SCIM has no account to secure" do
    assert_no_difference -> { AuditEvent.where(action: "sso.account_secured").count } do
      scim(:post, "/Users", new_user)
    end
  end

  test "create answers with a Location header" do
    scim(:post, "/Users", new_user)

    assert_equal JSON.parse(response.body).dig("meta", "location"), response.headers["Location"]
  end

  test "startIndex and count are clamped" do
    assert_equal 1, scim(:get, "/Users?startIndex=-5&count=-1")["startIndex"]
    assert_equal 0, JSON.parse(response.body)["itemsPerPage"]
    assert_operator scim(:get, "/Users?count=100000")["itemsPerPage"], :<=, Scim::V2::UsersController::MAX_COUNT
    assert_operator scim(:get, "/Users?startIndex=99999999999999")["startIndex"], :<=, Scim::V2::UsersController::MAX_START_INDEX
  end

  test "unknown SCIM paths are SCIM 404s" do
    body = scim(:get, "/Groups")

    assert_response :not_found
    assert_equal "404", body["status"]
    assert_match "application/scim+json", response.media_type
  end

  test "schema and resource type documents by id" do
    assert_equal "User", scim(:get, "/ResourceTypes/User")["id"]
    assert_equal USER_SCHEMA, scim(:get, "/Schemas/#{USER_SCHEMA}")["id"]
    scim(:get, "/Schemas/nope")

    assert_response :not_found

    scim(:get, "/ResourceTypes/Group")

    assert_response :not_found
  end

  test "rate limited requests get a SCIM 429 with Retry-After" do
    Rails.cache.clear
    limit = Rails.configuration.x.sso.scim_rate_limit
    Rails.configuration.x.sso.scim_rate_limit = limit
    store = ActiveSupport::Cache::MemoryStore.new
    with_class_method(Rails, :cache, -> { store }) do
      (limit + 1).times { process :get, "/scim/v2/ServiceProviderConfig", headers: scim_headers }
    end

    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    assert_equal "429", JSON.parse(response.body)["status"]
  end

  test "an unexpected failure is a SCIM 500, not an HTML error page" do
    with_class_method(SsoConnection, :authenticate_scim, ->(*) { raise "boom" }) do
      process :get, "/scim/v2/Users", headers: scim_headers
    end

    assert_response :internal_server_error
    assert_equal "500", JSON.parse(response.body)["status"]
    assert_match "application/scim+json", response.media_type
  end

  test "create can provision an inactive user" do
    scim(:post, "/Users", new_user(active: false))

    assert_response :created
    refute JSON.parse(response.body)["active"]
    assert_not @organization.memberships.exists?(user: User.find_by!(email_address: "new@acme.test"))
  end

  test "creating the same userName again is a 409 uniqueness error" do
    body = scim(:post, "/Users", new_user(userName: "anna@acme.test"))

    assert_response :conflict
    assert_equal "uniqueness", body["scimType"]
    assert_equal "409", body["status"]
  end

  test "creating the same externalId again is a 409" do
    scim(:post, "/Users", new_user(externalId: "idp-anna"))

    assert_response :conflict
    assert_nil User.find_by(email_address: "new@acme.test")
  end

  test "a deactivated user still counts as existing" do
    @membership.deactivate!
    scim(:post, "/Users", new_user(userName: "anna@acme.test"))

    assert_response :conflict
  end

  test "create rejects a userName outside the verified domain" do
    body = scim(:post, "/Users", new_user(userName: "eve@example.com"))

    assert_response :bad_request
    assert_equal "invalidValue", body["scimType"]
    assert_nil User.find_by(email_address: "eve@example.com")
  end

  test "create rejects bodies that are not JSON objects" do
    process :post, "/scim/v2/Users", params: "{nope", headers: scim_headers

    assert_response :bad_request
    assert_equal "invalidSyntax", JSON.parse(response.body)["scimType"]

    process :post, "/scim/v2/Users", params: "[1]", headers: scim_headers

    assert_response :bad_request
  end

  # --- PATCH ---

  test "Okta deactivates with a pathless value" do
    patch_user(@membership, [ { op: "replace", value: { active: false } } ])

    assert_response :success
    refute JSON.parse(response.body)["active"]
    assert_predicate @membership.reload, :deactivated?
    assert_equal "scim.user_deactivated", AuditEvent.where(organization: @organization).order(:id).last.action
  end

  test "Entra deactivates with a path and a string boolean" do
    patch_user(@membership, [ { op: "Replace", path: "active", value: "False" } ])

    assert_response :success
    assert_predicate @membership.reload, :deactivated?
  end

  test "reactivation restores access" do
    @membership.deactivate!
    patch_user(@membership, [ { op: "Replace", path: "active", value: "True" } ])

    assert_not_predicate @membership.reload, :deactivated?
    assert @member.reload.memberships.exists?(organization: @organization)
  end

  test "Okta updates the name with a hash value" do
    patch_user(@membership, [ { op: "replace", value: { name: { givenName: "Ann", familyName: "Lee" } } } ])

    assert_equal "Ann Lee", @member.reload.name
    assert_equal "scim.user_updated", AuditEvent.where(organization: @organization).order(:id).last.action
  end

  test "Entra updates parts of the name one by one" do
    patch_user(@membership, [ { op: "Replace", path: "name.givenName", value: "Annie" }, { op: "Replace", path: "name.familyName", value: "Smith" } ])

    assert_equal "Annie Smith", @member.reload.name
  end

  test "a lone givenName keeps the family name" do
    patch_user(@membership, [ { op: "Replace", path: "name.givenName", value: "Annie" } ])

    assert_equal "Annie Acme", @member.reload.name
  end

  test "displayName updates the name" do
    patch_user(@membership, [ { op: "replace", path: "displayName", value: "A. Acme" } ])

    assert_equal "A. Acme", @member.reload.name
  end

  test "emails and userName update the address within the domain" do
    patch_user(@membership, [ { op: "Replace", path: 'emails[type eq "work"].value', value: "anna.new@acme.test" } ])

    assert_equal "anna.new@acme.test", @member.reload.email_address

    patch_user(@membership, [ { op: "replace", value: { userName: "anna.final@acme.test", emails: [ { value: "anna.final@acme.test", primary: true } ] } } ])

    assert_equal "anna.final@acme.test", @member.reload.email_address
  end

  test "an address outside the domain is refused" do
    patch_user(@membership, [ { op: "Replace", path: "userName", value: "anna@elsewhere.test" } ])

    assert_response :bad_request
    assert_equal "anna@acme.test", @member.reload.email_address
  end

  test "externalId can be set and removed" do
    patch_user(@membership, [ { op: "Replace", path: "externalId", value: "idp-anna-2" } ])

    assert_equal "idp-anna-2", @membership.reload.scim_external_id

    patch_user(@membership, [ { op: "remove", path: "externalId" } ])

    assert_nil @membership.reload.scim_external_id
  end

  test "attributes the app does not use are ignored" do
    patch_user(@membership, [ { op: "Add", path: "urn:ietf:params:scim:schemas:extension:enterprise:2.0:User:department", value: "R&D" }, { op: "Replace", path: "active", value: "True" } ])

    assert_response :success
  end

  test "invalid patch bodies are 400" do
    scim(:patch, "/Users/#{@membership.id}", { Operations: [] })

    assert_response :bad_request

    patch_user(@membership, [ { op: "move", path: "active" } ])

    assert_response :bad_request

    patch_user(@membership, [ { op: "replace", path: "active", value: "maybe" } ])

    assert_response :bad_request

    patch_user(@membership, [ { op: "replace", value: "x" } ])

    assert_response :bad_request

    patch_user(@membership, [ "x" ])

    assert_response :bad_request
  end

  test "patching a member outside the domain cannot change their identity" do
    outsider = memberships(:carol_acme)
    patch_user(outsider, [ { op: "Replace", path: "userName", value: "carol@acme.test" } ])

    assert_response :bad_request
    assert_equal "mutability", JSON.parse(response.body)["scimType"]
    assert_equal "carol@example.com", users(:carol).reload.email_address

    patch_user(outsider, [ { op: "replace", path: "active", value: false } ])

    assert_response :success
  end

  # --- PUT ---

  test "put replaces the attributes" do
    scim(:put, "/Users/#{@membership.id}", new_user(userName: "anna@acme.test", externalId: "idp-anna-9", name: { givenName: "A", familyName: "B" }))

    assert_response :success
    assert_equal "idp-anna-9", @membership.reload.scim_external_id
    assert_equal "A B", @member.reload.name
  end

  test "put without active reactivates and without userName fails" do
    @membership.deactivate!
    scim(:put, "/Users/#{@membership.id}", { schemas: [ USER_SCHEMA ], userName: "anna@acme.test" })

    assert_not_predicate @membership.reload, :deactivated?

    scim(:put, "/Users/#{@membership.id}", { schemas: [ USER_SCHEMA ] })

    assert_response :bad_request
  end

  test "put with a taken externalId is a 409" do
    other = @organization.memberships.create!(user: User.create!(name: "Bo", email_address: "bo@acme.test", password: SecureRandom.hex(16)), scim_external_id: "idp-bo")
    scim(:put, "/Users/#{other.id}", new_user(userName: "bo@acme.test", externalId: "idp-anna"))

    assert_response :conflict
  end

  # --- deactivation and deletion take access away at once ---

  test "deactivating ends the user's sessions and live connections" do
    open_session = @member.sessions.create!
    disconnected = []
    fake = Object.new
    fake.define_singleton_method(:where) { |current_user:| Object.new.tap { |remote| remote.define_singleton_method(:disconnect) { disconnected << current_user } } }

    with_class_method(ActionCable.server, :remote_connections, -> { fake }) do
      patch_user(@membership, [ { op: "replace", value: { active: false } } ])
    end

    assert_not Session.exists?(open_session.id)
    assert_includes disconnected, @member
  end

  test "a deactivated user's browser session no longer works" do
    sign_in_as(@member)
    get dashboard_path

    assert_response :success

    cookie = cookies[:session_id]
    patch_user(@membership, [ { op: "replace", value: { active: false } } ])
    cookies[:session_id] = cookie
    get dashboard_path

    assert_redirected_to new_session_path
  end

  test "a deactivated membership grants no access even with a live session in another browser" do
    @member.sessions.create!
    @membership.deactivate!

    assert_empty @member.memberships
    assert_not_includes @organization.memberships, @membership
    assert_includes @organization.all_memberships, @membership
  end

  test "delete removes the membership and the sessions but keeps the account" do
    session = @member.sessions.create!
    assert_difference -> { @organization.memberships.count }, -1 do
      scim(:delete, "/Users/#{@membership.id}")
    end

    assert_response :no_content
    assert User.exists?(@member.id)
    assert_not Session.exists?(session.id)
    assert_equal "scim.user_deleted", AuditEvent.where(organization: @organization).order(:id).last.action

    scim(:get, "/Users/#{@membership.id}")

    assert_response :not_found
  end

  test "the last owner can be neither deactivated nor deleted" do
    owner = memberships(:alice_acme)
    memberships(:bob_acme).update!(role: :member)
    @organization.memberships.where(role: "owner").where.not(id: owner.id).delete_all

    patch_user(owner, [ { op: "replace", value: { active: false } } ])

    assert_response :bad_request
    assert_equal "mutability", JSON.parse(response.body)["scimType"]
    assert_not_predicate owner.reload, :deactivated?

    scim(:delete, "/Users/#{owner.id}")

    assert_response :bad_request
    assert Membership.exists?(owner.id)
  end

  test "an owner can be deactivated when another owner remains" do
    owner = memberships(:alice_acme)
    @organization.memberships.create!(user: users(:staff), role: :owner)
    patch_user(owner, [ { op: "replace", value: { active: false } } ])

    assert_response :success
    assert_predicate owner.reload, :deactivated?
  end
end
