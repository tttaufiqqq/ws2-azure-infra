// k6 load test: the app's real journeys, as a mix of people, not one robot.
//
//   k6 run -e BASE_URL=https://ws2-shelter-<suffix>.malaysiawest.cloudapp.azure.com `
//          -e ACCOUNTS=accounts.json -e RATE=10 -e DURATION=10m `
//          --out json=run.json scripts/loadtest/journeys.js
//
// STATUS: written against the app's routes and validation rules (read from the
// code), NOT yet run against a cluster. See docs/loadtesting.md for what is
// verified and what is not.
//
// Run it from the machine on the WAF's allow-list. k6 reuses connections like a
// browser does (a new TLS handshake per request is a different test, see L4).
import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { SharedArray } from 'k6/data';
import { Counter } from 'k6/metrics';

const BASE = __ENV.BASE_URL;
if (!BASE) throw new Error('set -e BASE_URL=https://...');
const RATE = parseInt(__ENV.RATE || '10');        // journeys started per second, in total
const DURATION = __ENV.DURATION || '5m';

// accounts.json is never committed: { "reporters":[{email,password}], "caretakers":[...], "adopters":[...] }
const accounts = new SharedArray('accounts', () => [JSON.parse(open(__ENV.ACCOUNTS || './accounts.json'))]);
const IMG = open('./small.jpg', 'b');             // one tiny image, loaded once and shared by all VUs

const journeyOk = new Counter('journey_completed');
const journeyBad = new Counter('journey_failed');

// The mix of people (share of the total rate).
const mix = { browse: 0.45, report: 0.15, caretaker: 0.10, adopt: 0.30 };
function scenario(name) {
  const rate = Math.max(1, Math.round(RATE * mix[name]));
  return { executor: 'constant-arrival-rate', rate, timeUnit: '1s', duration: DURATION,
           preAllocatedVUs: rate * 4, maxVUs: rate * 20, exec: name };
}
export const options = {
  scenarios: {
    browse: scenario('browse'), report: scenario('report'),
    caretaker: scenario('caretaker'), adopt: scenario('adopt'),
  },
  thresholds: {
    http_req_failed: ['rate<0.01'],
    'http_req_duration{kind:read}': ['p(95)<2000'],
    'http_req_duration{kind:write}': ['p(95)<4000'],
    journey_failed: ['count<5'],
    checks: ['rate>0.99'],
  },
};

const pick = (arr) => arr[Math.floor(Math.random() * arr.length)];
const token = (html) => {
  const m = html.match(/name="_token"\s+value="([^"]+)"/) || html.match(/value="([^"]+)"\s+name="_token"/);
  return m ? m[1] : null;
};
const think = () => sleep(1 + Math.random() * 2);

function login(user) {
  const page = http.get(`${BASE}/login`, { tags: { kind: 'read', step: 'login_form' } });
  const res = http.post(`${BASE}/login`, { _token: token(page.body), email: user.email, password: user.password },
                        { tags: { kind: 'write', step: 'login' } });
  // a successful login ends on a page that is not /login
  return check(res, { 'logged in': (r) => r.status === 200 && !r.url.endsWith('/login') });
}
const finish = (ok) => (ok ? journeyOk.add(1) : journeyBad.add(1));

// ---- anonymous visitors: the cheap, common traffic
export function browse() {
  let ok = true;
  group('browse', () => {
    for (const p of ['/', '/about', '/rescue-map']) {
      const r = http.get(`${BASE}${p}`, { tags: { kind: 'read', step: 'browse' } });
      ok = check(r, { [`${p} 200`]: (x) => x.status === 200 }) && ok;
      think();
    }
  });
  finish(ok);
}

// ---- a member of the public reports a stray animal (needs 1 to 5 images and a pinned location)
export function report() {
  const u = pick(accounts[0].reporters);
  let ok = login(u);
  if (ok) group('report', () => {
    const form = http.get(`${BASE}/`, { tags: { kind: 'read', step: 'report_form' } });
    think();
    const body = {
      _token: token(form.body),
      latitude: String(2.19 + Math.random() * 0.02), longitude: String(102.25 + Math.random() * 0.02),
      address: 'K6 LOAD TEST ROAD', city: 'Melaka', state: 'Melaka',
      description: 'K6 load test report', additional_notes: 'created by k6, safe to purge',
      'images[]': http.file(IMG, 'k6.jpg', 'image/jpeg'),
    };
    const r = http.post(`${BASE}/reports`, body, { tags: { kind: 'write', step: 'report_submit' } });
    ok = check(r, { 'report accepted': (x) => x.status === 200 || x.status === 302 }) && ok;
  });
  finish(ok);
}

// ---- a caretaker works the rescue queue. Reads only: the status-change body was not verified.
export function caretaker() {
  const u = pick(accounts[0].caretakers);
  let ok = login(u);
  if (ok) group('caretaker', () => {
    const q = http.get(`${BASE}/rescues`, { tags: { kind: 'read', step: 'rescue_queue' } });
    ok = check(q, { 'queue 200': (x) => x.status === 200 }) && ok;
    think();
    http.get(`${BASE}/rescues/count/new`, { tags: { kind: 'read', step: 'rescue_count' } });
    const id = (q.body.match(/\/rescues\/(\d+)/) || [])[1];
    if (id) {
      const d = http.get(`${BASE}/rescues/${id}`, { tags: { kind: 'read', step: 'rescue_detail' } });
      ok = check(d, { 'rescue detail 200': (x) => x.status === 200 }) && ok;
    }
  });
  finish(ok);
}

// ---- a member of the public books a visit to adopt: browse animals, visit list, confirm
export function adopt() {
  const u = pick(accounts[0].adopters);
  let ok = login(u);
  if (ok) group('adopt', () => {
    const list = http.get(`${BASE}/animal`, { tags: { kind: 'read', step: 'animal_list' } });
    ok = check(list, { 'animal list 200': (x) => x.status === 200 }) && ok;
    const ids = [...list.body.matchAll(/\/animal\/(\d+)/g)].map((m) => m[1]);
    if (ids.length === 0) { ok = false; return; }
    think();
    const animal = pick(ids);
    http.get(`${BASE}/animal/${animal}`, { tags: { kind: 'read', step: 'animal_detail' } });
    think();
    const page = http.get(`${BASE}/booking:main`, { tags: { kind: 'read', step: 'booking_page' } });
    const t = token(page.body);
    http.post(`${BASE}/visit-list/add/${animal}`, { _token: t }, { tags: { kind: 'write', step: 'visit_add' } });
    const when = new Date(Date.now() + 3 * 86400000);
    const conf = http.post(`${BASE}/visit-list/confirm`, {
      _token: t, appointment_date: when.toISOString().slice(0, 10), appointment_time: '10:00',
      'animal_ids[]': animal, terms: '1',
    }, { tags: { kind: 'write', step: 'visit_confirm' } });
    ok = check(conf, { 'visit confirmed': (x) => x.status === 200 || x.status === 302 }) && ok;
    // The payment step is NOT exercised: it calls ToyyibPay. See docs/loadtesting.md.
  });
  finish(ok);
}
