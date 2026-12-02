// make load: constant arrival rate against /v1/results (see docs/performance.md).
// About 70% of the requests ask for a hot query (warmed in setup, so cache hits) and 30% for a
// query nobody asked before (cache misses), on both sources. Keys come from /out/keys.txt.
import http from 'k6/http';
import { check } from 'k6';
import { Rate } from 'k6/metrics';

const RATE = parseInt(__ENV.RATE || '200');
const DURATION = __ENV.DURATION || '60s';
const HOT_QUERIES = parseInt(__ENV.HOT_QUERIES || '200');
const HIT_SHARE = parseFloat(__ENV.HIT_SHARE || '0.7');
const BASE_URL = __ENV.BASE_URL || 'http://app:3000';
const SOURCES = ['google', 'bing'];
const WORDS = ['coffee', 'laptop', 'hotel', 'flights', 'pizza', 'running', 'shoes', 'insurance', 'python', 'rails', 'recipes', 'weather'];

const keys = open('/out/keys.txt').split('\n').map((line) => line.trim()).filter(Boolean);
if (keys.length === 0) throw new Error('/out/keys.txt has no API keys');

const hot = Array.from({ length: HOT_QUERIES }, (_, i) => ({
  source: SOURCES[i % 2],
  query: `${WORDS[i % WORDS.length]} ${WORDS[(i * 5) % WORDS.length]} hot ${i}`,
}));

const cacheHit = new Rate('cache_hit');

export const options = {
  scenarios: {
    search: {
      executor: 'constant-arrival-rate',
      rate: RATE,
      timeUnit: '1s',
      duration: DURATION,
      preAllocatedVUs: Math.max(50, Math.ceil(RATE / 4)),
      maxVUs: Math.max(200, RATE * 4),
    },
  },
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
  thresholds: {
    http_req_duration: [`p(95)<${__ENV.P95_MS || 500}`, `p(99)<${__ENV.P99_MS || 1000}`],
    http_req_failed: [`rate<${__ENV.MAX_ERROR_RATE || 0.01}`],
    'http_req_duration{kind:hit}': ['max>=0'], // declared so that the per-kind trends are reported
    'http_req_duration{kind:miss}': ['max>=0'],
  },
};

// __VU and __ITER exist only inside the default function; setup() has neither, so it uses key 0.
function get(source, query, kind, slot = 0) {
  const key = keys[slot % keys.length];
  return http.get(`${BASE_URL}/v1/results?source=${source}&query=${encodeURIComponent(query)}`, {
    headers: { Authorization: `Bearer ${key}` },
    tags: { kind },
  });
}

// Fills the cache with the hot pool so that its requests are hits from the first second.
export function setup() {
  for (const { source, query } of hot) {
    const res = get(source, query, 'warmup');
    if (res.status !== 200) throw new Error(`warm-up failed: ${res.status} ${res.body}`);
  }
}

export default function () {
  let res;
  if (Math.random() < HIT_SHARE) {
    const hit = hot[Math.floor(Math.random() * hot.length)];
    res = get(hit.source, hit.query, 'hit', __VU + __ITER);
  } else {
    res = get(SOURCES[Math.floor(Math.random() * 2)], `cold ${__VU} ${__ITER} ${Date.now()} ${Math.random()}`, 'miss', __VU + __ITER);
  }
  const ok = check(res, { 'status 200': (r) => r.status === 200 });
  if (ok) cacheHit.add(res.json('request.cached') === true);
}

const ms = (value) => (value === undefined ? 'n/a' : `${value.toFixed(1)} ms`);

// Metrics are missing when the run aborted before any request (e.g. setup failed); report n/a then.
const values = (data, name) => (data.metrics[name] ? data.metrics[name].values : {});

export function handleSummary(data) {
  const duration = values(data, 'http_req_duration');
  const failed = values(data, 'http_req_failed');
  const reqs = values(data, 'http_reqs');
  const lines = [
    `k6 constant-arrival-rate ${RATE}/s for ${DURATION} against ${BASE_URL}`,
    `requests: ${reqs.count || 0} (${(reqs.rate || 0).toFixed(1)} RPS achieved)`,
    `latency: p50 ${ms(duration.med)}, p95 ${ms(duration['p(95)'])}, p99 ${ms(duration['p(99)'])}, max ${ms(duration.max)}`,
    `errors: ${failed.rate === undefined ? 'n/a' : `${(failed.rate * 100).toFixed(2)}%`} of requests`,
    `cache hits: ${data.metrics.cache_hit ? (data.metrics.cache_hit.values.rate * 100).toFixed(1) : 'n/a'}% of served responses`,
    `dropped iterations: ${data.metrics.dropped_iterations ? data.metrics.dropped_iterations.values.count : 0}`,
  ];
  for (const kind of ['hit', 'miss']) {
    const metric = data.metrics[`http_req_duration{kind:${kind}}`];
    if (metric) lines.push(`  ${kind}: p50 ${ms(metric.values.med)}, p95 ${ms(metric.values['p(95)'])}, p99 ${ms(metric.values['p(99)'])}`);
  }
  const text = `${lines.join('\n')}\n`;
  return { '/out/k6_summary.json': JSON.stringify(data, null, 2), '/out/load.txt': text, stdout: `\n${text}` };
}
