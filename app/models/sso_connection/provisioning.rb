# What an identity provider may do to the organization's users through SCIM (ADR 0037). The
# SCIM resource id of a user is the id of their membership, so a resource is always inside one
# organization. Every change is audited with the actor "SCIM".
module SsoConnection::Provisioning
  extend ActiveSupport::Concern

  class Error < StandardError
    attr_reader :scim_type

    def initialize(message, scim_type: nil)
      super(message)
      @scim_type = scim_type
    end
  end
  class Conflict < Error; end
  class Invalid < Error; end

  # Memberships including the deactivated ones, with their users.
  def scim_memberships
    organization.all_memberships.includes(:user)
  end

  # attributes: user_name (email), external_id, name, active. Creates the user (unusable random
  # password) unless the email belongs to a user already, then the membership with the default role.
  def provision_user!(attributes)
    email = attributes[:user_name].to_s.strip.downcase
    ensure_in_domain!(email)

    transaction do
      user = User.find_by(email_address: email)
      raise Conflict.new("userName #{email} exists already", scim_type: "uniqueness") if user && organization.all_memberships.exists?(user: user)

      if user
        user.secure_for_sso!(organization:)
      else
        user = User.create!(email_address: email, name: attributes[:name].presence || email.partition("@").first, password: SecureRandom.hex(32))
      end

      external_id = attributes[:external_id].presence
      raise Conflict.new("externalId exists already", scim_type: "uniqueness") if external_id && organization.all_memberships.exists?(scim_external_id: external_id)

      membership = organization.all_memberships.create!(user:, role: new_member_role, scim_external_id: external_id, sso_linked_at: Time.current, deactivated_at: (Time.current if attributes[:active] == false))
      audit_scim("scim.user_created", membership, email:, role: membership.role, active: !membership.deactivated?)
      membership
    end
  rescue ActiveRecord::RecordInvalid => error
    raise_invalid(error)
  rescue ActiveRecord::RecordNotUnique
    raise Conflict.new("the user exists already", scim_type: "uniqueness")
  end

  # attributes may hold user_name, external_id (nil clears), name, active; only given attributes change.
  def update_provisioned_user!(membership, attributes)
    transaction do
      user = membership.user
      changes = {}
      # The identity provider owns the identity of people in its verified domain only. Changing the
      # email or name of any other member would let it take over an account that is not its own.
      if (attributes.include?(:user_name) || attributes[:name].present?) && !email_in_domain?(user.email_address)
        raise Invalid.new("this user is not managed by SCIM (email outside #{email_domain})", scim_type: "mutability")
      end
      if attributes.include?(:user_name)
        email = attributes[:user_name].to_s.strip.downcase
        ensure_in_domain!(email)
        changes[:email_address] = email
      end
      changes[:name] = attributes[:name] if attributes[:name].present?
      user.update!(changes) if changes.any?
      membership.update!(scim_external_id: attributes[:external_id].presence) if attributes.include?(:external_id)

      changed = user.saved_changes.keys & %w[email_address name]
      changed << "external_id" if membership.saved_change_to_scim_external_id?
      active_changed = apply_active(membership, attributes[:active])
      changed << "active" if active_changed
      audit_scim(active_changed && membership.deactivated? ? "scim.user_deactivated" : "scim.user_updated", membership, email: user.email_address, changed:)
      membership
    end
  rescue ActiveRecord::RecordInvalid => error
    raise_invalid(error)
  rescue ActiveRecord::RecordNotUnique
    raise Conflict.new("userName or externalId exists already", scim_type: "uniqueness")
  end

  # DELETE: the membership goes, the account stays (it may belong to other organizations); every
  # session of the user ends. The last owner cannot be deleted.
  def deprovision_user!(membership)
    transaction do
      email = membership.user.email_address
      raise Invalid.new("the last owner cannot be removed", scim_type: "mutability") unless membership.destroy

      membership.user.sessions.destroy_all
      audit_scim("scim.user_deleted", membership, email:)
    end
  end

  private
    # A taken email or externalId is SCIM's 409 uniqueness error; anything else is a 400.
    def raise_invalid(error)
      errors = error.record.errors
      raise Conflict.new(errors.full_messages.to_sentence, scim_type: "uniqueness") if errors.of_kind?(:scim_external_id, :taken) || errors.of_kind?(:email_address, :taken)

      raise Invalid.new(errors.full_messages.to_sentence, scim_type: "invalidValue")
    end

    def ensure_in_domain!(email)
      raise Invalid.new("userName must be an email address in #{email_domain}", scim_type: "invalidValue") unless email_in_domain?(email) && email.match?(URI::MailTo::EMAIL_REGEXP)
    end

    # Returns true when the active state changed. nil leaves it as it is.
    def apply_active(membership, active)
      return false if active.nil? || active == !membership.deactivated?

      active ? membership.reactivate! : membership.deactivate!
      true
    rescue Membership::LastOwner
      raise Invalid.new("the last owner cannot be deactivated", scim_type: "mutability")
    end

    def audit_scim(action, membership, **metadata)
      AuditEvent.record(action, subject: membership, metadata: metadata.merge(actor: "SCIM"), organization:, actor: nil)
    end
end
