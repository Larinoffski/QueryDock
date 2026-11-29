# Search activity of an organization for its dashboard: counts of served searches by day (UTC, like
# the usage counters) and the latest requests.
module Organization::Activity
  extend ActiveSupport::Concern

  CHART_DAYS = 14

  CHART_CACHE_TTL = 60.seconds

  # Everything the live dashboard shows besides usage, queried once: the job computes it once for
  # all its renders (locale and role variants) and passes it to the partial.
  Stats = Data.define(:today, :days, :latest)

  def dashboard_stats
    date = Time.now.utc.to_date # one date for both, so a midnight in between cannot split them
    count = searches_today(today: date)
    Stats.new(today: count, days: daily_search_counts(today: date, today_count: count), latest: latest_searches)
  end

  def searches_today(today: Time.now.utc.to_date)
    searches.served.where(created_at: today.beginning_of_day..).count
  end

  # [[date, count]] for the last `days` days, oldest first, zero-filled. The past days come from one
  # grouped query cached for CHART_CACHE_TTL (key: organization and UTC day, so it rolls over at
  # midnight); today is always live.
  def daily_search_counts(days: CHART_DAYS, today: Time.now.utc.to_date, today_count: searches_today(today:))
    since = (today - (days - 1)).beginning_of_day
    counts = Rails.cache.fetch("dashboard:chart:#{id}:#{today}:#{days}", expires_in: CHART_CACHE_TTL) do
      searches.served.where(created_at: since...today.beginning_of_day).group("DATE(created_at)").count
    end
    (days - 1).downto(0).map { |ago| date = today - ago; [ date, ago.zero? ? today_count : counts.fetch(date, 0) ] }
  end

  def latest_searches(count = 10)
    searches.latest(count).to_a
  end
end
