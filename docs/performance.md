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

TODO:numbers from the runs above, with the commit they were measured on.

## Bottleneck and fix

TODO:what the profiles and plans showed, the change made, and the before/after numbers.
