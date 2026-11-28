namespace :sso do
  desc "Verify an organization's SSO email domain (platform admin action, ADR 0036): sso:verify_domain ORG=<organization slug>"
  task verify_domain: :environment do
    slug = ENV["ORG"].presence or abort "ORG=<organization slug> is required"
    connection = Organization.find_by(slug:)&.sso_connection or abort "No SSO connection for organization #{slug.inspect}"

    begin
      connection.verify!
    rescue ActiveRecord::RecordInvalid => error
      abort "Cannot verify #{connection.email_domain}: #{error.record.errors.full_messages.to_sentence}"
    end
    AuditEvent.record("sso.domain_verified", subject: connection, metadata: { domain: connection.email_domain, by: "rake" }, organization: connection.organization, actor: nil)
    puts "Verified #{connection.email_domain} for #{connection.organization.name}."
  end
end
