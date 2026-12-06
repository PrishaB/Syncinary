'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

process.env.SERPAPI_KEY = 'test-serpapi-key';

const {
  app,
  setRecommendationDeps,
  resetRecommendationDeps,
  resetRecommendationRateLimits,
  RECOMMENDATION_IP_LIMIT,
  RECOMMENDATION_USER_LIMIT,
} = require('./server');
const { createGeminiClient } = require('./geminiClient');
const { createRecommendationDataLoader, createRecommendationStore } = require('./recommendationData');
const { buildRecommendationPayload } = require('./llmDataFilter');
const { buildRecommendationPrompt, RECOMMENDATION_OUTPUT_SCHEMA } = require('./recommendationPrompt');

const UID = 'u1';
const GEMINI_KEY = 'test-gemini-key-do-not-leak';

const VALID_REPLY = {
  summary: 'A trip',
  destinations: [
    {
      id: 'd1',
      name: 'Lisbon',
      region: null,
      rationale: 'Sunny',
      matchedPreferences: [],
      estimatedCostPerPerson: { amount: 900, currency: 'USD' },
    },
  ],
  activities: [],
  itinerary: [],
  assumptions: [],
  warnings: [],
};

// In-memory stand-in for the slice of Firestore that recommendationData.js uses.
function fakeFirestore(docs) {
  const snap = (path) => ({ id: path.split('/')[1], exists: path in docs, data: () => docs[path] });
  const calls = { getAll: 0 };
  const added = [];
  return {
    calls,
    added,
    // `failAdds` makes that many leading add() calls throw, to exercise the retry.
    failAdds: 0,
    failReads: false,
    reads: [],
    collection(c) {
      return {
        doc: (id) => ({
          path: `${c}/${id}`,
          get: async () => snap(`${c}/${id}`),
          collection: (sub) => ({
            orderBy: () => ({
              limit: () => ({
                get: async () => {
                  this.reads.push(`${c}/${id}/${sub}`);
                  if (this.failReads) throw new Error('LEAK_read_failed');
                  return { docs: (docs[`${c}/${id}/${sub}`] || []).map((data) => ({ data: () => data })) };
                },
              }),
            }),
            add: async (record) => {
              if (this.failAdds > 0) {
                this.failAdds -= 1;
                throw new Error('LEAK_firestore_unavailable');
              }
              added.push({ path: `${c}/${id}/${sub}`, record });
              return { id: `rec${added.length}` };
            },
          }),
        }),
      };
    },
    getAll: async (...refs) => {
      calls.getAll += 1;
      return refs.map((r) => snap(r.path));
    },
  };
}

const DOCS = {
  'groups/g1': {
    name: 'Trip',
    inviteCode: 'LEAK_invite',
    memberIds: [UID, 'u2'],
    members: { [UID]: { username: 'LEAK_name', email: 'LEAK_email', role: 'owner' } },
  },
  'groups/g2': { memberIds: ['other'] },
  'users/u1': { username: 'LEAK_name', email: 'LEAK_email', preferences: { activities: ['hiking'] } },
  'users/u2': { username: 'LEAK_name2', email: 'LEAK_email2' },
};

const BODY = {
  groupId: 'g1',
  search: { destination: 'Lisbon', startDate: '2026-06-01', query: 'JFK to LIS' },
  travelResults: [{ type: 'flight', price: 300, carrier: 'TAP' }],
};

const geminiReply = (text) => async () => ({
  ok: true,
  status: 200,
  json: async () => ({ candidates: [{ content: { parts: [{ text }] } }] }),
});

function setup({ geminiFetch, loadRawData, geminiClient, docs = DOCS } = {}) {
  resetRecommendationRateLimits();
  const geminiRequests = [];
  const calls = { verify: 0, load: 0 };
  const firestore = fakeFirestore(docs);
  const loader = createRecommendationDataLoader(firestore);
  const store = createRecommendationStore(firestore, { delayMs: 0, serverTimestamp: () => 'SERVER_TS' });
  setRecommendationDeps({
    log: () => {},
    verifyIdToken: async (header) => {
      calls.verify += 1;
      if (header !== 'Bearer good-token') throw new Error('bad token');
      return { uid: UID };
    },
    loadRawData:
      loadRawData ||
      ((args) => {
        calls.load += 1;
        return loader.loadRawData(args);
      }),
    saveRecommendation: (args) => store.saveRecommendation(args),
    geminiClient:
      geminiClient ||
      createGeminiClient({
        apiKey: GEMINI_KEY,
        fetchImpl:
          geminiFetch ||
          ((url, init) => {
            geminiRequests.push(init.body);
            return geminiReply(JSON.stringify(VALID_REPLY))();
          }),
      }),
  });
  return { geminiRequests, calls, firestore };
}

async function post(body, { token = 'good-token', raw } = {}) {
  const server = app.listen(0);
  try {
    await new Promise((resolve) => (server.listening ? resolve() : server.once('listening', resolve)));
    const headers = { 'Content-Type': 'application/json' };
    if (token) headers.Authorization = `Bearer ${token}`;
    const response = await fetch(`http://127.0.0.1:${server.address().port}/recommendations`, {
      method: 'POST',
      headers,
      body: raw !== undefined ? raw : JSON.stringify(body),
    });
    return { status: response.status, headers: response.headers, body: await response.json() };
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test.afterEach(() => resetRecommendationDeps());

test('[104-4] POST /recommendations with a valid token returns the parsed recommendation', async () => {
  const { geminiRequests } = setup();
  const res = await post(BODY);
  assert.equal(res.status, 200);
  assert.equal(res.body.ok, true);
  assert.deepEqual(res.body.data, VALID_REPLY);
  assert.equal(geminiRequests.length, 1);
});

test('[104-6] the recommendation is saved before the response, with id and createdAt', async () => {
  const { firestore } = setup();
  const res = await post({ ...BODY, uid: 'attacker' });
  assert.equal(res.status, 200);
  assert.equal(firestore.added.length, 1);
  const [{ path, record }] = firestore.added;
  assert.equal(path, 'groups/g1/previousRecommendations');
  assert.deepEqual(record, {
    groupId: 'g1',
    requestedBy: UID,
    request: BODY.search,
    data: VALID_REPLY,
    createdAt: 'SERVER_TS',
  });
  assert.equal(res.body.id, 'rec1');
  assert.ok(!Number.isNaN(Date.parse(res.body.createdAt)));
});

test('[104-6] one failed write is retried and the call still succeeds', async () => {
  const { firestore } = setup();
  firestore.failAdds = 1;
  const res = await post(BODY);
  assert.equal(res.status, 200);
  assert.equal(firestore.added.length, 1);
});

test('[104-6] two failed writes return 503 persist_failed with no data and no leaked error', async () => {
  const { firestore } = setup();
  firestore.failAdds = 2;
  const res = await post(BODY);
  assert.equal(res.status, 503);
  assert.equal(res.body.error, 'persist_failed');
  assert.ok(!('data' in res.body));
  assert.ok(!JSON.stringify(res.body).includes('LEAK_'));
  assert.equal(firestore.added.length, 0);
});

test('[104-6] requests that fail before a valid reply write nothing', async () => {
  const cases = [
    { geminiFetch: async () => ({ ok: false, status: 500, json: async () => ({}) }) },
    { geminiFetch: geminiReply('not json') },
    { geminiFetch: geminiReply(JSON.stringify({ nope: true })) },
  ];
  for (const options of cases) {
    const { firestore } = setup(options);
    assert.notEqual((await post(BODY)).status, 200);
    assert.equal(firestore.added.length, 0);
  }
  const { firestore } = setup();
  await post({ ...BODY, groupId: 'g2' });
  await post({ ...BODY, groupId: 'missing' });
  await post(BODY, { token: 'bad' });
  assert.equal(firestore.added.length, 0);
});

test('the Gemini request carries the search and results but no identity data, and ignores a body uid', async () => {
  const { geminiRequests } = setup();
  await post({ ...BODY, uid: 'attacker', requestingUserId: 'attacker' });
  const sent = geminiRequests[0];
  assert.match(sent, /hiking/);
  assert.match(sent, /JFK to LIS/);
  assert.match(sent, /TAP/);
  for (const leak of ['LEAK_', 'attacker', 'good-token', 'username', 'email', 'inviteCode']) {
    assert.ok(!sent.includes(leak), `request leaked ${leak}`);
  }
});

test('a missing or rejected token returns 401 without touching Firestore or Gemini', async () => {
  const { calls, geminiRequests } = setup();
  for (const token of [null, 'bad-token']) {
    const res = await post(BODY, { token });
    assert.equal(res.status, 401);
    assert.equal(res.body.error, 'unauthenticated');
  }
  assert.equal(calls.load, 0);
  assert.equal(geminiRequests.length, 0);
});

test('[104-2] a malformed body returns 400 invalid_input', async () => {
  setup();
  const bodies = [
    {},
    { ...BODY, groupId: 5 },
    { ...BODY, groupId: 'a/b' },
    { ...BODY, search: 'x' },
    { ...BODY, travelResults: {} },
    { ...BODY, travelResults: ['x'] },
  ];
  for (const body of bodies) {
    const res = await post(body);
    assert.equal(res.status, 400, JSON.stringify(body));
    assert.equal(res.body.error, 'invalid_input');
  }
  assert.equal((await post(null, { raw: '{not json' })).status, 400);
});

test('an oversized body returns 413', async () => {
  const { calls } = setup();
  const res = await post({ ...BODY, search: { query: 'x'.repeat(40000) } });
  assert.equal(res.status, 413);
  assert.equal(res.body.error, 'payload_too_large');
  assert.equal(calls.load, 0);
});

test('an unknown group returns 404', async () => {
  setup();
  const res = await post({ ...BODY, groupId: 'missing' });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, 'unknown_group');
});

test('[104-3] a non-member gets 403 and member user docs are never read', async () => {
  const { firestore, geminiRequests } = setup();
  const res = await post({ ...BODY, groupId: 'g2' });
  assert.equal(res.status, 403);
  assert.equal(res.body.error, 'not_a_member');
  assert.equal(firestore.calls.getAll, 0);
  assert.equal(geminiRequests.length, 0);
});

test('[104-3] a non-member never reaches Gemini even when the loader returns the whole group', async () => {
  const geminiClient = { calls: 0, generateRecommendation: async () => (geminiClient.calls += 1) };
  setup({
    geminiClient,
    loadRawData: async () => ({
      groups: { g2: { memberIds: ['other', 'u2'], budget: { max: 500 } } },
      users: { other: { preferences: { activities: ['LEAK_pref'] } }, u2: DOCS['users/u2'] },
      previousSearches: [],
      travelResults: [],
    }),
  });
  const res = await post({ ...BODY, groupId: 'g2' });
  assert.equal(res.status, 403);
  assert.equal(res.body.error, 'not_a_member');
  // The filter refuses before buildRecommendationPrompt runs, so Gemini is never called.
  assert.equal(geminiClient.calls, 0);
});

test('[104-2] no preferences, search or results returns 422 empty_payload', async () => {
  setup({ loadRawData: async () => ({ groups: { g1: { memberIds: [UID] } }, users: {} }) });
  const res = await post({ groupId: 'g1' });
  assert.equal(res.status, 422);
  assert.equal(res.body.error, 'empty_payload');
});

test('a search with no results is still enough to recommend from', async () => {
  setup();
  const res = await post({ groupId: 'g1', search: BODY.search });
  assert.equal(res.status, 200);
});

test('[104-2] Gemini failures map to their status and never echo upstream text', async () => {
  const cases = [
    [{ ok: false, status: 429, headers: { get: () => '7' } }, 429, 'rate_limited'],
    [{ ok: false, status: 500, text: async () => 'boom upstream', headers: { get: () => null } }, 502, 'upstream_error'],
    [{ ok: true, status: 200, json: async () => ({ candidates: [] }) }, 502, 'invalid_response'],
  ];
  for (const [response, status, error] of cases) {
    setup({ geminiFetch: async () => response });
    const res = await post(BODY);
    assert.equal(res.status, status);
    assert.equal(res.body.error, error);
    assert.ok(!JSON.stringify(res.body).includes('boom'));
    if (error === 'rate_limited') assert.equal(res.headers.get('retry-after'), '7');
  }

  setup({
    geminiFetch: async () => {
      throw Object.assign(new Error('aborted'), { name: 'AbortError' });
    },
  });
  const timeout = await post(BODY);
  assert.equal(timeout.status, 504);
  assert.equal(timeout.body.error, 'timeout');

  setup({
    geminiFetch: async () => {
      throw new Error(`connect failed ${GEMINI_KEY}`);
    },
  });
  const net = await post(BODY);
  assert.equal(net.status, 502);
  assert.equal(net.body.error, 'network_error');
  assert.ok(!JSON.stringify(net.body).includes(GEMINI_KEY));
});

test('[104-2] a missing Gemini key returns 503 missing_api_key', async () => {
  const saved = process.env.GEMINI_API_KEY;
  delete process.env.GEMINI_API_KEY;
  try {
    setup({ geminiClient: createGeminiClient({ fetchImpl: async () => {} }) });
    const res = await post(BODY);
    assert.equal(res.status, 503);
    assert.equal(res.body.error, 'missing_api_key');
  } finally {
    if (saved !== undefined) process.env.GEMINI_API_KEY = saved;
  }
});

test('[104-4] Gemini replies that are not valid JSON or the wrong shape return 502', async () => {
  setup({ geminiFetch: geminiReply('not json') });
  const notJson = await post(BODY);
  assert.equal(notJson.status, 502);
  assert.equal(notJson.body.error, 'invalid_json');

  setup({ geminiFetch: geminiReply('{"summary":1}') });
  const wrong = await post(BODY);
  assert.equal(wrong.status, 502);
  assert.equal(wrong.body.error, 'schema_mismatch');
});

test('[104-2] a loader failure returns 503 upstream_error with a fixed message', async () => {
  setup({
    loadRawData: async () => {
      throw new Error('firestore secret detail');
    },
  });
  const res = await post(BODY);
  assert.equal(res.status, 503);
  assert.equal(res.body.error, 'upstream_error');
  assert.ok(!res.body.message.includes('secret'));
});

test('[104-2] an unexpected throw returns 500 upstream_error', async () => {
  setup({
    geminiClient: {
      generateRecommendation: async () => {
        throw new Error('bug');
      },
    },
  });
  const res = await post(BODY);
  assert.equal(res.status, 500);
  assert.equal(res.body.error, 'upstream_error');
});

test('a user over the per-user limit gets 429 rate_limited without another Gemini call', async () => {
  const { geminiRequests } = setup();
  for (let i = 0; i < RECOMMENDATION_USER_LIMIT; i += 1) {
    assert.equal((await post(BODY)).status, 200);
  }
  const res = await post(BODY);
  assert.equal(res.status, 429);
  assert.equal(res.body.ok, false);
  assert.equal(res.body.error, 'rate_limited');
  assert.equal(typeof res.body.message, 'string');
  assert.match(res.headers.get('retry-after'), /^\d+$/);
  assert.equal(geminiRequests.length, RECOMMENDATION_USER_LIMIT);
});

test('a client IP over the per-IP limit gets 429 before its token is checked', async () => {
  const { calls } = setup();
  for (let i = 0; i < RECOMMENDATION_IP_LIMIT; i += 1) {
    assert.equal((await post(BODY, { token: 'bad-token' })).status, 401);
  }
  const res = await post(BODY);
  assert.equal(res.status, 429);
  assert.equal(res.body.error, 'rate_limited');
  assert.equal(calls.verify, RECOMMENDATION_IP_LIMIT);
});

const FULL_DOCS = {
  'groups/g1': {
    name: 'Trip',
    inviteCode: 'LEAK_invite',
    memberIds: [UID, 'u2'],
    budget: { min: 500, max: 2000, note: 'LEAK_note' },
    availableDates: { start: '2026-06-01', end: '2026-06-10' },
    sharedPreferences: { activities: ['hiking'] },
  },
  'users/u1': { username: 'LEAK_name', email: 'LEAK_email', preferences: { activities: ['museums'], preferredDestinations: ['Lisbon'] } },
  'users/u2': { username: 'LEAK_name2', email: 'LEAK_email2', preferences: { activities: ['beach'] } },
};

const FULL_REPLY = {
  ...VALID_REPLY,
  activities: [
    {
      id: 'a1',
      destinationId: 'd1',
      name: 'Tram 28',
      category: 'sightseeing',
      description: 'Ride the tram',
      estimatedCostPerPerson: { amount: 4, currency: 'USD' },
      durationHours: 2,
    },
  ],
  itinerary: [
    {
      day: 1,
      date: '2026-06-01',
      destinationId: 'd1',
      items: [{ timeOfDay: 'morning', activityId: 'a1', title: 'Tram 28', notes: null }],
    },
  ],
  assumptions: ['Flights are booked'],
  warnings: ['Peak season'],
};

test('[104-4] Firestore docs flow through filter, prompt and Gemini client to a schema-valid response', async () => {
  const requests = [];
  setup({
    docs: FULL_DOCS,
    geminiFetch: (url, init) => {
      requests.push(init.body);
      return geminiReply(JSON.stringify(FULL_REPLY))();
    },
  });
  const res = await post(BODY);
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.data, FULL_REPLY);
  for (const key of Object.keys(RECOMMENDATION_OUTPUT_SCHEMA)) assert.ok(key in res.body.data, key);
  assert.equal(requests.length, 1);

  const rawData = await createRecommendationDataLoader(fakeFirestore(FULL_DOCS)).loadRawData({
    uid: UID,
    groupId: 'g1',
    travelResults: BODY.travelResults,
  });
  const { payload } = buildRecommendationPayload(
    { requestingUserId: UID, groupId: 'g1', currentSearch: BODY.search },
    rawData,
  );
  const { prompt } = buildRecommendationPrompt(payload);
  const sent = JSON.parse(requests[0]).contents[0].parts[0].text;
  assert.ok(sent.startsWith(prompt));
  assert.deepEqual(JSON.parse(sent.slice(prompt.length + 2)), payload);
  assert.ok(!sent.includes('LEAK_'));
});

test('[104-4] malformed Gemini output is rejected with 502 and never returned or echoed', async () => {
  const valid = JSON.stringify(VALID_REPLY);
  const missingSummary = { ...VALID_REPLY };
  delete missingSummary.summary;
  const badEnum = {
    ...FULL_REPLY,
    itinerary: [{ ...FULL_REPLY.itinerary[0], items: [{ ...FULL_REPLY.itinerary[0].items[0], timeOfDay: 'midnight' }] }],
  };
  const cases = [
    ['prose', 'SECRET_model_prose here is a trip', 'invalid_json'],
    ['empty string', '', 'invalid_response'],
    ['top-level array', `[${valid}]`, 'schema_mismatch'],
    ['missing required key', JSON.stringify(missingSummary), 'schema_mismatch'],
    ['bad enum', JSON.stringify(badEnum), 'schema_mismatch'],
    ['steered summary only', '{"summary":"SECRET_steered"}', 'schema_mismatch'],
  ];
  for (const [label, text, error] of cases) {
    setup({ geminiFetch: geminiReply(text) });
    const res = await post(BODY);
    assert.equal(res.status, 502, label);
    assert.equal(res.body.error, error, label);
    assert.ok(!('data' in res.body), label);
    assert.ok(!JSON.stringify(res.body).includes('SECRET'), label);
  }
});

const PREVIOUS_DATA = {
  ...VALID_REPLY,
  destinations: [{ ...VALID_REPLY.destinations[0], name: 'PREV_Madeira' }],
  itinerary: [{ day: 1, date: null, destinationId: 'd1', items: [{ timeOfDay: 'morning', title: 'PREV_Hike', notes: null }] }],
};

test('[104-3] a refresh sends the latest saved plan of this group to Gemini, never a forged or other one', async () => {
  const docs = {
    ...DOCS,
    'groups/g1/previousRecommendations': [{ data: PREVIOUS_DATA }],
    'groups/g2/previousRecommendations': [{ data: { ...VALID_REPLY, destinations: [{ name: 'OTHER_Group' }] } }],
  };
  const { geminiRequests } = setup({ docs });
  const forged = { destinations: ['FORGED_Place'] };
  const res = await post({ ...BODY, previousRecommendation: forged });
  assert.equal(res.status, 200);
  assert.match(geminiRequests[0], /PREV_Madeira/);
  assert.match(geminiRequests[0], /PREV_Hike/);
  assert.ok(!/FORGED_Place|OTHER_Group/.test(geminiRequests[0]));
});

test('[104-3] the first run sends no previousRecommendation, and a failed read does not fail the call', async () => {
  const first = setup();
  await post(BODY);
  assert.ok(!first.geminiRequests[0].includes('previousRecommendation": {'));

  const broken = setup({ docs: { ...DOCS, 'groups/g1/previousRecommendations': [{ data: PREVIOUS_DATA }] } });
  broken.firestore.failReads = true;
  const res = await post(BODY);
  assert.equal(res.status, 200);
  assert.ok(!broken.geminiRequests[0].includes('PREV_Madeira'));
  assert.ok(!JSON.stringify(res.body).includes('LEAK_'));
});

test('[104-3] a non-member never causes previousRecommendations to be read', async () => {
  const { firestore } = setup();
  assert.equal((await post({ ...BODY, groupId: 'g2' })).status, 403);
  assert.deepEqual(firestore.reads, []);
});
