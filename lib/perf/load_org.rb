# The dedicated organization behind the performance targets (make seed-volume, make load): its
# rows are the only ones the targets ever delete. Never usable in a deployed environment (ADR 0039).
module Perf
  module LoadOrg
    SLUG = "load-test"
    USERS = 20
    SEED_KEYS = 5
    SAFE_DEPLOY_ENVS = %w[local test load].freeze

    # Weighted action list (repeats are weights), in the shape of real traffic.
    AUDIT_ACTIONS = ([ "user.signed_in" ] * 40 + [ "user.signed_out" ] * 25 + [ "api_key.created" ] * 8 + [ "api_key.revoked" ] * 4 +
      [ "membership.role_changed" ] * 3 + [ "membership.removed" ] * 2 + [ "invitation.created" ] * 5 + [ "invitation.accepted" ] * 3 +
      [ "user.settings_updated" ] * 6 + [ "organization.updated" ] * 2 + [ "user.sign_in_failed" ] * 2).freeze
    WORDS = %w[coffee laptop hotel flights pizza running shoes insurance python rails recipes weather
      marathon guitar camera garden mortgage yoga phone bicycle].freeze

    module_function

    def guard!
      return if SAFE_DEPLOY_ENVS.include?(ENV["DEPLOY_ENV"])

      abort "Refusing to run: DEPLOY_ENV=#{ENV['DEPLOY_ENV'].inspect} is not one of #{SAFE_DEPLOY_ENVS.join(', ')}"
    end

    def find
      Organization.find_by(slug: SLUG)
    end

    # Pro plan (no hard cap) so that the quota never refuses a load-test request.
    def find_or_create!
      guard!
      # Effective plan pro needs an active subscription status; without it the free hard cap (100) applies.
      # No Stripe ids: ReportUsageJob skips organizations without a Stripe customer.
      organization = Organization.find_or_create_by!(slug: SLUG) { |org| org.assign_attributes(name: "Load test", country: "US") }
      organization.update!(plan: "pro", subscription_status: "active")
      organization
    end

    # USERS users (one shared throwaway password digest, inserted in bulk) as members, the first as owner.
    def users(organization)
      digest = BCrypt::Password.create("load-test-password", cost: 4)
      now = Time.current
      rows = (1..USERS).map { |n| { email_address: "load-user-#{n}@load-test.invalid", name: "Load User #{n}", password_digest: digest, created_at: now, updated_at: now } }
      User.insert_all(rows, unique_by: :email_address)
      users = User.where(email_address: rows.pluck(:email_address)).order(:id).to_a
      users.each_with_index { |user, index| organization.memberships.find_or_create_by!(user:) { |m| m.role = index.zero? ? "owner" : "member" } }
      users
    end

    # Fresh keys with a known plaintext; the previous load keys are revoked.
    def issue_keys(organization, count, prefix:)
      organization.api_keys.where(revoked_at: nil).where("name LIKE 'load-%'").update_all(revoked_at: Time.current)
      Array.new(count) { |n| ApiKey.issue!(organization:, name: "load-#{prefix}-#{n + 1}", audit: false) }
    end
  end
end
