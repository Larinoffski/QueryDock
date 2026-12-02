require_relative "../perf/load_org"

namespace :perf do
  desc "Bulk-insert ROWS (default 2000000) audit_events and searches for the load-test organization over 90 days; idempotent (ADR 0039)"
  task seed_volume: :environment do
    rows = Integer(ENV.fetch("ROWS", "2000000"))
    abort "ROWS must be positive" unless rows.positive?
    organization = Perf::LoadOrg.find_or_create!
    users = Perf::LoadOrg.users(organization)
    keys = organization.api_keys.where(revoked_at: nil).pluck(:id)
    keys = Perf::LoadOrg.issue_keys(organization, Perf::LoadOrg::SEED_KEYS, prefix: "seed").map(&:id) if keys.empty?
    connection = ActiveRecord::Base.connection
    org_id = organization.id
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # Clearing audit_events needs the append-only trigger out of the way. DISABLE TRIGGER is
    # transactional and takes an ACCESS EXCLUSIVE lock: no other session ever sees the table
    # unprotected, and an error rolls back with the trigger still enabled. Only this organization's
    # rows are deleted, and Perf::LoadOrg.guard! refuses deployed environments.
    connection.transaction do
      connection.execute("ALTER TABLE audit_events DISABLE TRIGGER audit_events_append_only")
      connection.execute("DELETE FROM audit_events WHERE organization_id = #{org_id}")
      connection.execute("ALTER TABLE audit_events ENABLE TRIGGER audit_events_append_only")
      connection.execute("DELETE FROM searches WHERE organization_id = #{org_id}")
    end

    # Row n gets a timestamp that grows with n (ids follow time) and is denser towards today.
    created_at = "((now() AT TIME ZONE 'utc') - interval '90 days' * (1 - power(g::float8 / #{rows}, 0.667)))"
    sql_array = ->(values) { "ARRAY[#{values.map { |value| connection.quote(value) }.join(',')}]" }
    pick = ->(values, random) { "(#{sql_array.call(values)})[1 + floor(#{random} * #{values.size})::int]" }

    actors = sql_array.call(users.map { |user| user.id.to_s })
    connection.execute(<<~SQL)
      INSERT INTO audit_events (organization_id, actor_id, action, subject_type, subject_id, metadata, ip, user_agent, created_at)
      SELECT #{org_id}, (#{actors})[1 + floor(power(r1, 2) * #{users.size})::int]::bigint,
        #{pick.call(Perf::LoadOrg::AUDIT_ACTIONS, 'r2')},
        CASE WHEN r3 < 0.3 THEN 'ApiKey' END, CASE WHEN r3 < 0.3 THEN (#{sql_array.call(keys.map(&:to_s))})[1 + floor(r4 * #{keys.size})::int]::bigint END,
        jsonb_build_object('seed', true, 'name', 'key-' || (g % 50)),
        '10.' || (r4 * 255)::int || '.' || (r1 * 255)::int || '.' || (r2 * 255)::int,
        #{pick.call([ "Mozilla/5.0 (Macintosh)", "Mozilla/5.0 (X11; Linux)", "curl/8.7" ], 'r3')},
        #{created_at}
      FROM (SELECT g, random() r1, random() r2, random() r3, random() r4 FROM generate_series(1, #{rows}) g) s
    SQL

    connection.execute(<<~SQL)
      INSERT INTO searches (organization_id, api_key_id, engine, q, params, status, http_status, duration_ms, cached, created_at)
      SELECT #{org_id}, (#{sql_array.call(keys.map(&:to_s))})[1 + floor(r1 * #{keys.size})::int]::bigint,
        CASE WHEN r2 < 0.6 THEN 'google' ELSE 'bing' END,
        #{pick.call(Perf::LoadOrg::WORDS, 'power(r3, 2)')} || ' ' || #{pick.call(Perf::LoadOrg::WORDS, 'r4')},
        jsonb_build_object('page', 1 + (r1 * 3)::int, 'country', 'us', 'language', 'en'),
        CASE WHEN r5 < 0.93 THEN 'success' WHEN r5 < 0.97 THEN 'invalid_parameter' ELSE 'quota_exceeded' END,
        CASE WHEN r5 < 0.93 THEN 200 WHEN r5 < 0.97 THEN 422 ELSE 429 END,
        CASE WHEN r6 < 0.7 THEN 2 + floor(r3 * 8)::int ELSE 40 + floor(power(r4, 3) * 400)::int END,
        r6 < 0.7,
        #{created_at}
      FROM (SELECT g, random() r1, random() r2, random() r3, random() r4, random() r5, random() r6 FROM generate_series(1, #{rows}) g) s
    SQL

    connection.execute("VACUUM (ANALYZE) audit_events")
    connection.execute("VACUUM (ANALYZE) searches")
    seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1)
    puts "Seeded organization #{Perf::LoadOrg::SLUG.inspect} (id #{org_id}): #{rows} audit_events and #{rows} searches in #{seconds}s"
  end

  desc "Create the load-test organization and KEYS (default 20) fresh API keys; prints one KEY=<plaintext> line per key"
  task load_org: :environment do
    organization = Perf::LoadOrg.find_or_create!
    Perf::LoadOrg.users(organization)
    keys = Perf::LoadOrg.issue_keys(organization, Integer(ENV.fetch("KEYS", "20")), prefix: Time.now.utc.strftime("%m%d%H%M%S"))
    keys.each { |key| puts "KEY=#{key.plaintext}" }
  end
end
