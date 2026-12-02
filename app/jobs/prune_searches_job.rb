# Deletes Search rows older than the retention (SEARCH_LOG_RETENTION_DAYS, default 30; scheduled
# daily, see config/schedule.yml and ADR 0028). Rows hold raw client input (q), so they do not live forever.
class PruneSearchesJob < ApplicationJob
  def perform
    Search.where(created_at: ...Rails.configuration.x.api.search_log_retention.ago).in_batches.delete_all
  end
end
