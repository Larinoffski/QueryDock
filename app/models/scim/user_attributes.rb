# Translates SCIM user documents and PATCH operations into the attributes SsoConnection::Provisioning
# understands: user_name, external_id, name, active. Only attributes that were given are returned.
#
# PATCH differs between identity providers (ADR 0036): Okta sends operations without a path and a
# hash value ({ "op": "replace", "value": { "active": false } }); Microsoft Entra ID sends a path
# per operation, capitalized operation names and booleans as strings ({ "op": "Replace", "path":
# "active", "value": "False" }). Attributes this app has no use for (phone numbers, groups,
# enterprise extension) are ignored, as Entra sends them in every sync.
module Scim::UserAttributes
  class InvalidPatch < StandardError
    attr_reader :scim_type

    def initialize(message, scim_type: "invalidSyntax")
      super(message)
      @scim_type = scim_type
    end
  end

  EMAIL_PATH = /\Aemails(\[[^\]]*\])?(\.value)?\z/i

  module_function

  # A whole User document (POST, PUT): an absent externalId is nil, an absent active is true.
  def from_resource(resource)
    { external_id: nil, active: true }.merge(resource_attributes(resource))
  end

  # A PATCH request's Operations, applied on top of the current name (for given or family name only changes).
  def from_patch(operations, current_name: nil)
    raise InvalidPatch, "Operations must be a non-empty array" unless operations.is_a?(Array) && operations.any?

    parts = {}
    attributes = {}
    operations.each do |operation|
      raise InvalidPatch, "each operation must be an object" unless operation.is_a?(Hash)

      op = operation["op"].to_s.downcase
      raise InvalidPatch, "unsupported op #{operation["op"].inspect}" unless %w[add replace remove].include?(op)

      apply_operation(attributes, parts, op, operation["path"].to_s, operation["value"])
    end
    attributes[:name] = merged_name(parts, current_name) if parts.any? && !attributes.include?(:name)
    attributes
  end

  def resource_attributes(resource)
    attributes = {}
    attributes[:user_name] = resource["userName"].to_s if resource.include?("userName")
    attributes[:external_id] = resource["externalId"].presence&.to_s if resource.include?("externalId")
    attributes[:active] = boolean(resource["active"]) if resource.include?("active")
    attributes[:user_name] ||= primary_email(resource["emails"]) if primary_email(resource["emails"])
    name = name_from(resource)
    attributes[:name] = name if name
    attributes
  end

  def apply_operation(attributes, parts, op, path, value)
    if path.empty?
      raise InvalidPatch, "value must be an object when there is no path" unless value.is_a?(Hash)

      attributes.merge!(resource_attributes(value))
      return
    end

    case path
    when /\Aactive\z/i then attributes[:active] = boolean(value)
    when /\AuserName\z/i then attributes[:user_name] = value.to_s
    when /\AexternalId\z/i then attributes[:external_id] = (op == "remove" ? nil : value.presence&.to_s)
    when /\AdisplayName\z/i, /\Aname\.formatted\z/i then attributes[:name] = value.to_s if value.present?
    when /\Aname\.givenName\z/i then parts[:given] = value.to_s
    when /\Aname\.familyName\z/i then parts[:family] = value.to_s
    when /\Aname\z/i then parts.merge!(name_parts(value)) if value.is_a?(Hash)
    when EMAIL_PATH then (email = email_value(value)) && attributes[:user_name] = email.to_s
    end
  end

  def email_value(value)
    case value
    when Array then primary_email(value)
    when Hash then value["value"]
    else value
    end
  end

  def boolean(value)
    case value
    when true, false then value
    when /\Atrue\z/i then true
    when /\Afalse\z/i then false
    else raise InvalidPatch.new("active must be a boolean", scim_type: "invalidValue")
    end
  end

  def primary_email(emails)
    return unless emails.is_a?(Array)

    entries = emails.grep(Hash)
    (entries.find { |entry| entry["primary"] == true } || entries.find { |entry| entry["type"] == "work" } || entries.first)&.dig("value")
  end

  # The display name of a whole document: name.formatted, else givenName + familyName, else displayName.
  def name_from(resource)
    name = resource["name"]
    name = {} unless name.is_a?(Hash)
    name["formatted"].presence || [ name["givenName"], name["familyName"] ].compact_blank.join(" ").presence || resource["displayName"].presence
  end

  def name_parts(name)
    { given: name["givenName"], family: name["familyName"] }.compact
  end

  def merged_name(parts, current_name)
    current = current_name.to_s.split
    given = parts.fetch(:given) { current.first.to_s }
    family = parts.fetch(:family) { current.drop(1).join(" ") }
    [ given, family ].compact_blank.join(" ").presence
  end
end
