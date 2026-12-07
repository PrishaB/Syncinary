'use strict';

// 502-7 (#155): the paid search routes need a Firebase ID token and are
// rate-limited per IP and per user, so nobody can spend the team's SerpApi
// quota anonymously or in a loop.
const test = require('node:test');
const assert = require('node:assert/strict');

process.env.SERPAPI_KEY = 'test-serpapi-key';

const {
  app,
  setFlightFetch,
  resetFlightFetch,
  setSearchVerifyIdToken,
  resetSearchAuth,
  SEARCH_IP_LIMIT,
  SEARCH_USER_LIMIT,
} = require('./server');

const FLIGHTS = '/flights?origin=ORD&destination=LAX&departureDate=2026-12-10';
const PAID_ROUTES = [
  FLIGHTS,
  '/flights/return?departureToken=d',
  '/flights/booking?bookingToken=b',
  '/hotels?location=Paris&checkInDate=2026-12-10&checkOutDate=2026-12-12',
  '/airports?q=IND',
  '/cities?q=Paris',
  '/hotel-places?q=Hilton',
  '/places?q=Louvre',
];

// Accepts "Bearer good-<uid>" and records every header it was asked about.
let verified;
function fakeVerifier() {
  verified = [];
  setSearchVerifyIdToken(async (header) => {
    verified.push(header);
    const match = /^Bearer good-(\w+)$/.exec(header ?? '');
    if (!match) throw new Error('Firebase: token expired for uid secret-detail');
    return { uid: match[1] };
  });
}

let upstreamCalls;
test.beforeEach(() => {
  fakeVerifier();
  upstreamCalls = 0;
  setFlightFetch(async () => {
    upstreamCalls++;
    return { json: async () => ({ best_flights: [{ price: 100 }] }) };
  });
});

test.afterEach(() => {
  resetFlightFetch();
  resetSearchAuth();
});

async function withServer(run) {
  const server = app.listen(0, '127.0.0.1');
  try {
    if (!server.listening) await new Promise((resolve) => server.once('listening', resolve));
    const base = `http://127.0.0.1:${server.address().port}`;
    return await run(async (path, token) => {
      const response = await fetch(base + path, {
        headers: token === undefined ? {} : { Authorization: token },
      });
      return { status: response.status, headers: response.headers, body: await response.json() };
    });
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('[502-7] every paid route refuses a request with no token', async () => {
  await withServer(async (get) => {
    for (const path of PAID_ROUTES) {
      const response = await get(path);
      assert.equal(response.status, 401, path);
      assert.deepEqual(response.body, { error: 'unauthenticated' }, path);
    }
  });
  assert.equal(upstreamCalls, 0, 'SerpApi must not be called without a token');
});

test('[502-7] a forged, expired or malformed token is refused without saying why', async () => {
  await withServer(async (get) => {
    for (const token of ['Bearer forged', 'Bearer ', 'good-alice', 'Basic abc']) {
      const response = await get(FLIGHTS, token);
      assert.equal(response.status, 401, token);
      assert.deepEqual(response.body, { error: 'unauthenticated' });
      assert.doesNotMatch(JSON.stringify(response.body), /expired|secret-detail|Firebase/);
    }
  });
  assert.equal(upstreamCalls, 0);
});

test('[502-7] a valid token reaches SerpApi, and the verifier sees the raw header', async () => {
  await withServer(async (get) => {
    const response = await get(FLIGHTS, 'Bearer good-alice');
    assert.equal(response.status, 200);
    assert.deepEqual(response.body, [{ price: 100 }]);
  });
  assert.equal(upstreamCalls, 1);
  assert.deepEqual(verified, ['Bearer good-alice']);
});

test('[502-7] each user is capped per minute, and one user cannot use up another\'s searches', async () => {
  await withServer(async (get) => {
    for (let i = 0; i < SEARCH_USER_LIMIT; i++) {
      assert.equal((await get(FLIGHTS, 'Bearer good-alice')).status, 200, `request ${i + 1}`);
    }
    const limited = await get(FLIGHTS, 'Bearer good-alice');
    assert.equal(limited.status, 429);
    assert.deepEqual(limited.body, { error: 'rate_limited' });
    assert.ok(Number(limited.headers.get('retry-after')) > 0, 'Retry-After tells the client when to retry');
    // The limit spans every paid route, not just /flights.
    assert.equal((await get('/places?q=Louvre', 'Bearer good-alice')).status, 429);
    assert.equal((await get(FLIGHTS, 'Bearer good-bob')).status, 200);
  });
  assert.equal(upstreamCalls, SEARCH_USER_LIMIT + 1);
});

test('[502-7] a flood from one address is cut off before any token is verified', async () => {
  await withServer(async (get) => {
    for (let i = 0; i < SEARCH_IP_LIMIT; i++) await get(FLIGHTS, 'Bearer forged');
    const before = verified.length;
    const response = await get(FLIGHTS, 'Bearer good-alice');
    assert.equal(response.status, 429);
    assert.equal(verified.length, before, 'no token work once the address is over its limit');
  });
  assert.equal(upstreamCalls, 0);
});

test('[502-7] routes that do not spend search quota are not behind the search guard', async () => {
  await withServer(async (get) => {
    // /recommendations and /groups have their own auth; neither is counted here.
    const response = await get('/groups/g1/preferences');
    assert.equal(response.status, 401);
    assert.deepEqual(verified, [], 'the search verifier was not consulted');
  });
});
