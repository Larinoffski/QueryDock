# Performance

How to measure the Search API and what the output files mean. Method and reasoning: ADR 0039. All numbers
come from one laptop running Docker: compare runs on the same machine before and after a change, nothing else.
Everything is written to `tmp/perf/` (git-ignored). Heavy targets are run by hand; none of them is part of CI.

## Run order

```sh
make build                   # dev image, once (new gem benchmark-ips)
make seed-volume             # 2,000,000 audit_events + 2,000,000 searches for the load-test org (ROWS=... to change)
make bench                   # benchmarks and query plans
make profile                 # CPU and memory profiles (PROFILE_N=500 searches, MEMORY_N=100 for the memory report)
make load                    # builds the prod image, runs k6 (RATE=200 DURATION=60s)
make down ENV=load           # stops the load stack afterwards
```

Run them one at a time and keep other heavy programs closed, so the numbers are not noise.

## Targets

### `make seed-volume [ROWS=2000000]`

Creates the organization `load-test` (pro plan, 20 users, 5 API keys) and inserts `ROWS` rows into `audit_events`
and `ROWS` into `searches` with one `generate_series` statement each, then `VACUUM (ANALYZE)`. Timestamps cover
the last 90 days, denser towards today, and grow with the id like real data. Searches: 60/40 google/bing, 70%
cached, 93% success. Idempotent: it deletes the organization's previous rows first. The append-only trigger
is switched off only inside the clearing transaction (ADR 0039) and the task refuses any `DEPLOY_ENV` other
than local, test and load. It runs against the development database (`ENV=local`).

### `make bench`

`perf/bench.rb`, in the development stack. `benchmark-ips` for `Serp::PageGenerator`, the parsers, generate plus
parse, and `Serp.search` miss (`no_cache`) versus hit (Redis), per engine (`BENCH_TIME`, `BENCH_WARMUP` seconds).
Then `EXPLAIN (ANALYZE, BUFFERS)` of the audit-log list (first page, deep page, count, filters, actor lookup) and of the
dashboard queries for the load-test organization. Needs `make seed-volume` first for the plans.

### `make profile [PROFILE_N=500]`

`perf/profile.rb`: `PROFILE_N` cache-miss searches through `Serp.search` under `stackprof` (wall clock, then cpu
clock, 1 ms interval, raw samples) and `MEMORY_N` searches under `memory_profiler`.

### `make load [RATE=200 DURATION=60s]`

Starts the `prod` image with its own PostgreSQL, Redis and Sidekiq worker (`compose.load.yaml`, `envs/load.env`,
database `querydock_load`), creates 20 API keys for the load-test organization (`rake perf:load_org`), warms 200 hot
queries, and runs `perf/k6/search.js` (`grafana/k6` 0.57.0) from a container on the same network: a
`constant-arrival-rate` scenario of `RATE` requests per second against `/api/v1/search`, google and bing, about
70% hot queries (cache hits) and 30% unique ones (misses). Thresholds: p95 under 500 ms, p99 under 1000 ms,
errors under 1% (`P95_MS`, `P99_MS`, `MAX_ERROR_RATE` override them). Puma: `make load WEB_CONCURRENCY=4
RAILS_MAX_THREADS=5` (defaults 2 and 5). The stack stays up after the run so you can inspect it.

## Files in `tmp/perf/`

| File | From | Meaning |
|---|---|---|
| `bench.txt` | bench | Short summary: iterations per second and milliseconds per call, execution time, top plan node and buffers per query |
| `bench_full.txt` | bench | Full benchmark-ips output and every `EXPLAIN (ANALYZE, BUFFERS)` plan |
| `stackprof.json` | profile | Wall-clock profile as JSON (open it in speedscope) |
| `stackprof_wall.dump`, `stackprof_cpu.dump` | profile | Raw stackprof dumps, input for `stackprof` reports and flame graphs |
| `profile.txt` | profile | Top 20 frames by self time, wall and cpu |
| `memory.txt` | profile | Allocated and retained memory and objects by gem, file, location and class (top 20) |
| `keys.raw`, `keys.txt` | load | The load-test API keys in plaintext (throwaway; revoked by the next run) |
| `k6_summary.json` | load | Full k6 summary (all metrics and threshold results) |
| `load.txt` | load | Short summary: RPS achieved, p50, p95, p99, error rate, cache hit share, dropped iterations |
| `docker_stats.txt` | load | `docker stats --no-stream` of app, worker, postgres and redis before and after the run |

### Opening the flame graph

- speedscope: open <https://www.speedscope.app> (or `npx speedscope tmp/perf/stackprof.json`) and drop `tmp/perf/stackprof.json`.
- d3 flame graph: `make sh`, then `bundle exec stackprof --d3-flamegraph tmp/perf/stackprof_wall.dump > tmp/perf/flamegraph.html` and open that file on the host.
- Text: `bundle exec stackprof tmp/perf/stackprof_wall.dump --method 'Serp::PageGenerator#html'` for one method.

Reading the load result: if `dropped iterations` is above zero the server could not keep the arrival rate (the
latency numbers then understate the problem). Lower `RATE` until the thresholds pass to find the sustainable rate.

## Results

Baseline, measured on the developer's laptop (Apple silicon, Docker, 15.7 GiB) with the code before the
parser change. Prod image, 2 Puma workers x 5 threads, own PostgreSQL and Redis, rate limits raised.

### Load (`make load`, 200 req/s for 60 s, about 70% cache hits)

| | requests | RPS | p50 | p95 | p99 | max | errors | cache hits |
|---|---|---|---|---|---|---|---|---|
| all | 12,201 | 197.3 | 4.9 ms | 11.8 ms | 25.7 ms | 256.3 ms | 0% | 69.8% |
| hit | | | 4.1 ms | 8.8 ms | 21.5 ms | | | |
| miss | | | 8.1 ms | 14.2 ms | 28.8 ms | | | |

Thresholds (p95 < 500 ms, p99 < 1000 ms, errors < 1%) pass with a wide margin; the rate was sustained (RPS within 1.5% of the
arrival rate). A miss costs about 4 ms more than a hit; a hit still costs 4.1 ms, which is request overhead (routing, key
lookup, usage counters in Redis, the `searches` insert, JSON, logging), not the SERP: `Serp.search` on a hit is 0.1 ms.

`docker stats` (app, before then after): memory 173 MiB then 378 MiB (jemalloc growth under 2 workers, no sign of a
leak in one minute), CPU idle at both snapshots (the snapshot is taken after the run). Postgres 53 then 94 MiB, Redis 11 then 18 MiB,
worker 151 then 198 MiB.

### Benchmarks (`make bench`, 2,000,000 rows per table)

| Job | google | bing |
|---|---|---|
| `PageGenerator.html` | 0.90 ms | 0.79 ms |
| parse | 1.83 ms | 2.13 ms |
| generate + parse | 2.77 ms | 2.96 ms |
| `Serp.search` miss | 3.00 ms | 3.23 ms |
| `Serp.search` hit | 0.099 ms | 0.093 ms |

A hit is about 30x cheaper than a miss. Parsing is 60-65% of a miss.

Query plans for the load-test organization (2 M `audit_events`, 2 M `searches`, warm cache):

| Query | Execution | Plan |
|---|---|---|
| audit log page 1 | 0.12 ms | Incremental Sort over backward scan of `(organization_id, created_at)` |
| audit log page 2500 (offset 50,000) | 14.5 ms | same, reads 50,020 index entries (the cost of offset pagination) |
| audit log filtered by action, last 7 days | 0.05 / 0.03 ms | same index, stops at the limit |
| audit log exact count (pagination, removed in the fix below) | 76.7 ms | Parallel Seq Scan: the organization owns every row, so no index can do better than reading the table |
| audit log actor lookup (latest 5,000) | 1.5 ms | Hash Join over the index |
| dashboard searches today | 5.7 ms | Aggregate over the index |
| dashboard 14-day chart | 107.9 ms | Bitmap Heap Scan of 416 k rows (this organization has 30 k searches a day) |
| dashboard latest searches | 0.07 ms | primary key, backward |

No query does an avoidable Seq Scan or a full Sort: every list is served by the existing `(organization_id, created_at)` indexes, so
no migration was added. The two slow ones are volume, not plan: the count and the chart touch hundreds of thousands of rows of a single
tenant. Candidates if a real tenant gets there: a capped count (`LIMIT 10001`) or `pagy` countless pagination for the audit log, and
daily counters (a rollup table or Redis) for the chart. The dashboard refresh is throttled (ADR 0033), so the chart runs at most once per
interval per organization.

### Profile (`make profile`, 500 cache misses through `Serp.search`)

27.6% self time in `Nokogiri::XML::XPathContext#evaluate`, 8% GC sweeping, 6.4% `String#gsub!`, 6.3% `Nokogiri::HTML4::Document.read_memory`,
2.8% `Zlib.deflate` (cache compression), 5.5% total in `xpath_query_from_css_rule` (CSS to XPath translation). Allocations (100 searches):
about 54 MB, of which 61% in Nokogiri (markup builder 9.5 MB, HTML parse 8.5 MB, node and searchable 11.6 MB), 4.3 MB in the page generator;
retained memory is 12.6 kB (no leak).

### After the change (re-run 2026-11-29, same laptop and settings)

| Run | Before | After |
|---|---|---|
| `make load` (RATE=200, 60 s), all requests | 197.3 RPS, p50 4.9 / p95 11.8 / p99 25.7 ms, max 256.3 ms, 0% errors | 196.4 RPS, p50 4.7 / p95 11.1 / p99 19.6 ms, max 246.2 ms, 0% errors |
| `make load`, cache hits (70%) | p50 4.1 / p95 8.8 / p99 21.5 ms | p50 4.0 / p95 7.8 / p99 14.7 ms |
| `make load`, cache misses (30%) | p50 8.1 / p95 14.2 / p99 28.8 ms | p50 7.9 / p95 13.4 / p99 23.0 ms |
| `make profile`, `XPathContext#evaluate` self time | 27.6% | 33.0% (CSS translation no longer in the top 20) |
| `make bench`, `Serp.search` miss google / bing | 326.8 / 306.4 i/s | 327.9 / 287.5 i/s |
| Audit log page query on 2M rows | 76.8 ms `COUNT(*)` + page query | 0.034 ms (countless, no `COUNT(*)`; the old count now measures 82.2 ms) |
| `DashboardRefreshJob#perform` on 2M rows, warm chart cache | 86.8 ms, 3 queries | 11.3 ms, 2 queries (cold cache: 89.2 ms, 3 queries) |

Reading: the load numbers are within run-to-run noise (single 60 s runs; p99 is the least stable figure), as expected — the hot API path was already fast and the parser change gave no measurable gain. The real wins are on the 2M-row organization: the audit log no longer counts all rows on every page, and the dashboard refresh no longer re-runs the 14-day aggregation (~100 ms) while the chart cache is warm. `XPathContext#evaluate` grew as a share only because the translation overhead it used to sit next to is gone; libxml2's XPath evaluation itself is now the floor of the miss path.

## Bottleneck and fix

Where the time goes on the miss path: the SERP is generated as HTML and parsed back (ADR 0024), and parsing is 60-65% of a miss. In
the parser, `XPathContext#evaluate` plus the CSS translation is the largest block. Each result is queried 4-5 times
(`node.at_css("h3")`, `cite`, `.VwiC3b`, ...), about 60 queries per page.

Change: the parsers' `css` and `at_css` calls go through `Serp::Parsers::Base#all` and `#one`, which translate each selector to XPath once per
process (cached per scope kind) and evaluate it with `xpath` and `at_xpath`. A micro-probe (50 calls on one node) showed
`at_css("a")` at 324 us against 188 us for `at_xpath(".//a")`, and `at_css(".VwiC3b")` at 492 us against 298 us for an equivalent
precompiled expression: 40-45% of a `css` call is translation and setup. Output is unchanged (golden files pass, plus a test that selectors are translated once).

Measured result (`make bench BENCH_TIME=5`, parser jobs, same session, before then after):

| Job | before | after |
|---|---|---|
| parse google | 540.7 i/s (1.85 ms) | 556.9 i/s (1.80 ms) |
| parse bing | 454.0 i/s (2.20 ms) | 450.0 i/s (2.22 ms) |
| `Serp.search` miss google | 326.8 i/s | 334.4 i/s |
| `Serp.search` miss bing | 306.4 i/s | 300.9 i/s |

Parser result, honest reading: no measurable gain; the difference is about 3% on google and none on bing, inside the benchmark's noise (+-3%). The per-call overhead in the
probe is real, but at about 60 queries a page it is a few percent of the parse. The remaining cost is libxml2 evaluating the descendant and
class-token (`contains(concat(...))`) predicates, and the Nokogiri object allocation, which a cache cannot remove. Dropping the `normalize-space` call from the class predicate (tried, no measurable gain) did not help either.
The change is kept because it is small, covered, and removes a pure per-call cost; it is recorded as no measurable gain.

### Fix with a measured effect: audit-log pagination and dashboard stats

The two slow queries of the 2 M-row organization (`make bench`, before then after, same machine):

| | before | after |
|---|---|---|
| Audit log list: queries per request | `SELECT COUNT(*)` for the page count (Parallel Seq Scan, 76.8 ms) plus the page (0.03 ms) | the page only, `LIMIT 26` (0.03 ms, 4 buffers); the 77 ms count is gone |
| `DashboardRefreshJob#perform`, chart cache empty | 89.7 ms, 3 queries on `searches` | 94.5 ms, 3 queries (unchanged: the first run fills the cache) |
| `DashboardRefreshJob#perform`, every run within 60 s | 86.8 ms, 3 queries | 14.4 ms, 2 queries (today's count and latest searches) |

- Audit log: `pagy(:countless, ...)` replaces the offset paginator, so no total is counted (ADR 0040); the list shows previous, current and next
  page links. Cost no longer grows with the size of the log.
- Dashboard: the job computes the stats once (`Organization#dashboard_stats`) and passes them to the four renders (2 locales x 2 roles); the partial
  falls back to computing them itself on a page load. The per-day chart counts of the past days are cached 60 s per organization and UTC day
  (`Rails.cache`), today is always live. The four renders were issuing 12 `searches` queries per run; Active Record's query cache already collapsed
  them to 3, so the stats change saves little by itself; the cache is what removes the 85 ms chart query from every burst after the first
  and from page loads.

What would move the load numbers (not done): at 70% hits the average request spends 4.1 ms in request overhead and 0.9 ms
(30% x 3 ms) in `Serp.search`, so the request path outside the SERP is the larger lever: profile `make load` with `stackprof` in the app
process, look at the `searches` insert and the Redis round trips per request (usage reserve, bill, rate limits), and the 2.8% cache
compression (`compress: false` for the SERP entries costs about 1 KB each more in Redis).
