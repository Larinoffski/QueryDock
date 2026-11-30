# make bench: micro-benchmarks of the SERP pipeline and EXPLAIN (ANALYZE, BUFFERS) of the heavy
# queries for the load-test organization. Run with bin/rails runner (development environment).
# Writes tmp/perf/bench.txt (summary) and tmp/perf/bench_full.txt (everything). See docs/performance.md.
require "benchmark/ips"
require "benchmark"
require "fileutils"
require_relative "../lib/perf/load_org"

Rails.logger.level = :warn
Rails.application.eager_load!
dir = Rails.root.join("tmp/perf")
FileUtils.mkdir_p(dir)

# Writes to every given IO, so benchmark-ips output lands on screen and in the full report.
class Tee
  def initialize(*ios) = @ios = ios
  def method_missing(name, ...) = @ios.map { |io| io.public_send(name, ...) }.first
  def respond_to_missing?(name, include_private = false) = @ios.first.respond_to?(name, include_private)
end

full = File.open(dir.join("bench_full.txt"), "w")
summary = []
log = ->(text = "") { puts text; full.puts text }

warmup = Float(ENV.fetch("BENCH_WARMUP", "2"))
time = Float(ENV.fetch("BENCH_TIME", "5"))
log.call "Benchmarks at #{Time.now.utc.iso8601}, ruby #{RUBY_VERSION}, warmup #{warmup}s, time #{time}s per job"

# CPU side: generate and parse one page per engine; then the full pipeline, cache miss versus hit.
queries = Serp::SOURCES.to_h { |engine| [ engine, Serp::Query.new(source: engine, query: "best running shoes for flat feet", country: "us", language: "en") ] }
pages = queries.transform_values { |query| Serp::PageGenerator.html(query) }
queries.each_value { |query| Serp.search(query) } # warms the cache for the hit jobs

real_stdout = $stdout
$stdout = Tee.new(real_stdout, full)
report = Benchmark.ips do |x|
  x.config(warmup:, time:)
  queries.each do |engine, query|
    x.report("PageGenerator.html #{engine}") { Serp::PageGenerator.html(query) }
    x.report("Parsers parse #{engine}") { Serp.parse(engine, pages.fetch(engine)) }
    x.report("generate+parse #{engine}") { Serp.parse(engine, Serp::PageGenerator.html(query)) }
    miss = Serp::Query.new(source: engine, query: query.query, no_cache: true)
    x.report("Serp.search miss #{engine}") { Serp.search(miss) }
    x.report("Serp.search hit #{engine}") { Serp.search(query) }
  end
end
$stdout = real_stdout

summary << "SERP pipeline (iterations per second, higher is better)"
report.entries.each { |entry| summary << format("  %-32s %10.1f i/s (+-%.1f%%)  %8.3f ms", entry.label, entry.ips, entry.ips_sd / entry.ips * 100, 1000 / entry.ips) }

# Database side: the audit-log list and the dashboard queries of the load-test organization.
organization = Perf::LoadOrg.find
if organization
  id = organization.id
  audit = organization.audit_events.order(created_at: :desc, id: :desc)
  explains = {
    "audit log page 1 (20 rows)" => audit.limit(20).to_sql,
    "audit log page 2500 (offset 50000)" => audit.limit(20).offset(50_000).to_sql,
    "audit log page 1 (countless, limit 26)" => audit.limit(26).to_sql,
    "audit log exact count (old pagination)" => organization.audit_events.select("COUNT(*)").to_sql,
    "audit log filtered by action" => audit.where(action: "user.signed_in").limit(20).to_sql,
    "audit log last 7 days" => audit.where(created_at: 7.days.ago..).limit(20).to_sql,
    "audit log actor filter lookup" => User.where(id: AuditEvent.where(organization_id: id).order(created_at: :desc).limit(AuditEventsController::ACTOR_LOOKBACK).select(:actor_id)).to_sql,
    "dashboard searches today" => organization.searches.served.where(created_at: Time.now.utc.beginning_of_day..).select("COUNT(*)").to_sql,
    "dashboard 14-day chart" => organization.searches.served.where(created_at: 13.days.ago.utc.beginning_of_day..).group("DATE(created_at)").select("DATE(created_at), COUNT(*)").to_sql,
    "dashboard latest searches" => organization.searches.latest(10).to_sql
  }
  summary << ""
  summary << "Queries for organization #{Perf::LoadOrg::SLUG.inspect} (EXPLAIN ANALYZE, BUFFERS; second run, warm cache)"
  log.call
  counts = ActiveRecord::Base.connection.select_rows("SELECT (SELECT count(*) FROM audit_events WHERE organization_id = #{id}), (SELECT count(*) FROM searches WHERE organization_id = #{id})").first
  summary << "  rows: #{counts[0]} audit_events, #{counts[1]} searches"
  explains.each do |name, sql|
    plan = nil
    2.times { plan = ActiveRecord::Base.connection.select_values("EXPLAIN (ANALYZE, BUFFERS) #{sql}") }
    log.call "== #{name}\n#{sql}\n#{plan.join("\n")}\n"
    execution = plan.grep(/Execution Time/).first.to_s[/[\d.]+ ms/]
    node = plan.first.to_s.strip.sub(/\s+\(cost.*/, "")
    buffers = plan.grep(/Buffers:/).first.to_s.strip
    summary << format("  %-36s %-12s %s | %s", name, execution, node, buffers)
  end

  # One dashboard refresh (stats, three renders per locale and role): wall time and SELECTs on searches.
  job = lambda do
    selects = 0
    ActiveRecord::Base.connection_pool.clear_query_cache # like a fresh job: the query cache is per executor run
    callback = ->(*, payload) { selects += 1 if payload[:sql].include?('FROM "searches"') && !payload[:cached] }
    seconds = ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { Benchmark.realtime { DashboardRefreshJob.perform_now(id) } }
    [ seconds * 1000, selects ]
  end
  job.call # loads templates and warms the database buffers, not reported
  Rails.cache.clear
  cold = job.call
  warm = Array.new(5) { job.call }.min_by(&:first)
  summary << ""
  summary << format("DashboardRefreshJob#perform for the organization: chart cache empty %.1f ms (%d queries on searches), best of 5 later runs %.1f ms (%d queries); SELECTs on searches served by the per-job query cache are not counted", *cold, *warm)
  log.call summary.last
else
  summary << ""
  summary << "No load-test organization: run `make seed-volume` first to include the query plans."
end

File.write(dir.join("bench.txt"), "#{summary.join("\n")}\n")
full.close
puts "\n#{summary.join("\n")}\n\nWrote #{dir}/bench.txt and bench_full.txt"
