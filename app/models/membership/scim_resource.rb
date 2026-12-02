# The SCIM 2.0 User representation of a membership. The SCIM id is the membership id: it is
# unique inside one organization and reveals nothing about users of other organizations.
module Membership::ScimResource
  extend ActiveSupport::Concern

  USER_SCHEMA = "urn:ietf:params:scim:schemas:core:2.0:User".freeze

  def to_scim(location)
    given, _, family = user.name.to_s.partition(" ")
    {
      schemas: [ USER_SCHEMA ],
      id: id.to_s,
      externalId: scim_external_id,
      userName: user.email_address,
      name: { formatted: user.name, givenName: given, familyName: family }.compact_blank,
      displayName: user.name,
      emails: [ { value: user.email_address, type: "work", primary: true } ],
      active: !deactivated?,
      meta: { resourceType: "User", created: created_at.iso8601, lastModified: updated_at.iso8601, location: location }
    }.compact
  end
end
