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

puts "Seeded. Demo login: demo@example.com / Demo-Passw0rd; platform admin: admin@example.com / Admin-Passw0rd"
