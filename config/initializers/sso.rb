# Enterprise SSO settings (ADR 0035, 0036, 0037).
Rails.application.configure do
  # Development and test fetch IdP metadata from the compose network (the mock IdP); everywhere
  # else the metadata host must resolve to a public address (ADR 0014: from the environment).
  config.x.sso.allow_internal_hosts = ENV.fetch("SSO_ALLOW_INTERNAL_METADATA_HOSTS") == "true"
  # Clock difference tolerated between this app and an IdP.
  config.x.sso.clock_drift = 5.seconds
  # An AuthnRequest has to be answered within this time.
  config.x.sso.request_ttl = 10.minutes
  # SCIM requests per organization token and per client IP, per minute.
  config.x.sso.scim_rate_limit = 300
end
