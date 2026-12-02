# Development data (make seed). Idempotent. Demo login: demo@example.com / Demo-Passw0rd
# The platform admin (admin@example.com / Admin-Passw0rd) may open /sidekiq and /pghero.
return unless Rails.env.development?

def seed_user(email, name:, password:, **attributes)
  User.find_or_create_by!(email_address: email) do |user|
    user.assign_attributes(name:, password:, password_confirmation: password, **attributes)
  end
end

def seed_membership(user, organization, role)
  Membership.find_or_create_by!(user:, organization:) { |membership| membership.role = role }
end

demo = seed_user("demo@example.com", name: "Demo User", password: "Demo-Passw0rd")
admin = seed_user("admin@example.com", name: "Platform Admin", password: "Admin-Passw0rd", admin: true)
other_owner = seed_user("owner@example.com", name: "Second Owner", password: "Owner-Passw0rd", locale: "es")

demo_org = Organization.find_or_create_by!(slug: "demo-org") { |org| org.name = "Demo Org"; org.country = "US" }
second_org = Organization.find_or_create_by!(slug: "second-org") { |org| org.name = "Second Org"; org.country = "ES" }

seed_membership(demo, demo_org, :owner)
seed_membership(admin, demo_org, :admin)
seed_membership(other_owner, second_org, :owner)
seed_membership(demo, second_org, :member)

if demo_org.memberships.count < 8
  Faker::Config.random = Random.new(42)
  5.times do |i|
    user = seed_user("member#{i + 1}@example.com", name: Faker::Name.name, password: "Member-Passw0rd")
    seed_membership(user, demo_org, i.zero? ? :admin : :member)
  end
end

demo_org.invitations.find_or_create_by!(email: "invited@example.com") { |invitation| invitation.invited_by = demo }

# One demo API key per demo organization. The plaintext exists only at creation, so it is printed
# when the key is created; re-seeding does not create (or reprint) it: run
# `make api-key ORG=<slug> NAME=<name>` for a new one.
[ [ demo_org, demo ], [ second_org, other_owner ] ].each do |organization, owner|
  if organization.api_keys.active.exists?(name: "Demo key")
    puts "API key \"Demo key\" of #{organization.name} exists already (shown only when it was created)."
  else
    key = ApiKey.issue!(organization:, name: "Demo key", created_by: owner)
    puts "API key for #{organization.name} (#{organization.slug}): #{key.plaintext}"
  end
end

# Activity for the dashboard chart and the audit log (once): searches over the last 14 days and a
# page and a half of audit events. The usage counter in Redis is not touched.
if demo_org.searches.none?
  random = Random.new(7)
  queries = [ "coffee beans", "best running shoes", "weather madrid", "rails turbo streams", "cheap flights", "pasta recipe" ]
  rows = Array.new(140) do
    at = random.rand(14 * 24 * 3600).seconds.ago
    status = random.rand < 0.9 ? [ "success", 200 ] : [ "invalid_parameter", 400 ]
    { organization_id: demo_org.id, engine: %w[google bing].sample(random:), q: queries.sample(random:), params: {}, status: status[0], http_status: status[1],
      duration_ms: 5 + random.rand(60), cached: random.rand < 0.4, created_at: at }
  end
  Search.insert_all(rows)
end

if demo_org.audit_events.where(action: "user.settings_updated").count < 5
  actions = %w[user.signed_in user.settings_updated membership.role_changed api_key.created api_key.revoked organization.updated]
  AuditEvent.insert_all(Array.new(40) do |i|
    { organization_id: demo_org.id, actor_id: [ demo.id, admin.id ][i % 2], action: actions[i % actions.size], metadata: { note: "seed ##{i}" },
      ip: "203.0.113.#{i + 1}", user_agent: "seed", created_at: (i * 7 + 3).hours.ago }
  end)
end

# Enterprise SSO for the demo organization against the mock IdP (compose service mock-saml): the
# domain is verified, JIT is on. Sign in with SSO at /sso/new, enter anyone@acme.test, pick any user
# name on the mock IdP's page and come back as a JIT member. The app reads the IdP metadata over the
# compose network (http://mock-saml:4000); the browser talks to http://localhost:4100.
sso = SsoConnection.find_or_initialize_by(organization: demo_org)
sso.assign_attributes(email_domain: "acme.test", idp_metadata_url: "http://mock-saml:4000/api/saml/metadata", jit_enabled: true) if sso.new_record?
sso.save!
sso.verify! unless sso.verified?
begin
  sso.refresh_metadata! unless sso.ready?
rescue SsoConnection::IdpMetadata::MetadataError => error
  puts "SSO: could not read the mock IdP metadata (#{error.message}). Is the mock-saml service up? Re-run make seed."
end
unless sso.scim_token?
  puts "SCIM token for #{demo_org.name} (shown once): #{sso.rotate_scim_token!}"
end

puts "Seeded. Demo login: demo@example.com / Demo-Passw0rd; platform admin: admin@example.com / Admin-Passw0rd"
