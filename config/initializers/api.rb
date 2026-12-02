# Search API limits from the environment (ADR 0014). Rate limits are requests per window: per API
# key, per organization (all its keys together) and per client IP (checked before authentication).
Rails.application.configure do
  config.x.api.rate_limit = ENV.fetch("API_RATE_LIMIT").to_i
  config.x.api.rate_window = ENV.fetch("API_RATE_WINDOW_SECONDS").to_i.seconds
  config.x.api.org_rate_limit = ENV.fetch("API_ORG_RATE_LIMIT").to_i
  config.x.api.ip_rate_limit = ENV.fetch("API_IP_RATE_LIMIT").to_i
  config.x.api.ip_rate_window = ENV.fetch("API_IP_RATE_WINDOW_SECONDS").to_i.seconds
  # Search rows older than this are deleted daily (PruneSearchesJob).
  config.x.api.search_log_retention = ENV.fetch("SEARCH_LOG_RETENTION_DAYS", "30").to_i.days
end
