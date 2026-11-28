# Search activity of an organization for its dashboard: counts of served searches by day (UTC, like
# the usage counters) and the latest requests.
module Organization::Activity
  extend ActiveSupport::Concern

  CHART_DAYS = 14

  def searches_today
    searches.served.where(created_at: Time.now.utc.beginning_of_day..).count
  end

  # [[date, count]] for the last `days` days, oldest first, zero-filled, from one grouped query.
  def daily_search_counts(days: CHART_DAYS)
    today = Time.now.utc.to_date
    counts = searches.served.where(created_at: (today - (days - 1)).beginning_of_day..).group("DATE(created_at)").count
    (days - 1).downto(0).map { |ago| date = today - ago; [ date, counts.fetch(date, 0) ] }
  end

  def latest_searches(count = 10)
    searches.latest(count).to_a
  end
end
