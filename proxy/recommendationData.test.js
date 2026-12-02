'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { createRecommendationDataLoader, createRecommendationStore } = require('./recommendationData');
const { MAX_MEMBERS } = require('./llmDataFilter');

function fakeFirestore(docs) {
  const snap = (path) => ({ id: path.split('/')[1], exists: path in docs, data: () => docs[path] });
  const calls = { getAll: [] };
  return {
    calls,
    collection: (c) => ({ doc: (id) => ({ path: `${c}/${id}`, get: async () => snap(`${c}/${id}`) }) }),
    getAll: async (...refs) => {
      calls.getAll.push(refs.length);
      return refs.map((r) => snap(r.path));
    },
  };
}

test('loads the group, member users and stamped travel results', async () => {
  const group = { memberIds: ['a', 'b'], name: 'Trip' };
  const fs = fakeFirestore({ 'groups/g': group, 'users/a': { preferences: {} }, 'users/b': { email: 'x' } });
  const raw = await createRecommendationDataLoader(fs).loadRawData({
    uid: 'a',
    groupId: 'g',
    travelResults: [{ type: 'flight', groupId: 'spoofed' }],
  });
  assert.deepEqual(raw.groups, { g: group });
  assert.deepEqual(Object.keys(raw.users), ['a', 'b']);
  assert.deepEqual(raw.previousSearches, []);
  assert.deepEqual(raw.travelResults, [{ type: 'flight', groupId: 'g' }]);
});

test('skips member docs that do not exist', async () => {
  const fs = fakeFirestore({ 'groups/g': { memberIds: ['a', 'gone'] }, 'users/a': {} });
  const raw = await createRecommendationDataLoader(fs).loadRawData({ uid: 'a', groupId: 'g', travelResults: [] });
  assert.deepEqual(Object.keys(raw.users), ['a']);
});

test('a missing group yields empty groups', async () => {
  const raw = await createRecommendationDataLoader(fakeFirestore({})).loadRawData({ uid: 'a', groupId: 'g', travelResults: [] });
  assert.deepEqual(raw.groups, {});
});

test('caps member reads at MAX_MEMBERS in a single getAll', async () => {
  const memberIds = Array.from({ length: MAX_MEMBERS + 10 }, (_, i) => `m${i}`);
  memberIds[0] = 'a';
  const fs = fakeFirestore({ 'groups/g': { memberIds } });
  await createRecommendationDataLoader(fs).loadRawData({ uid: 'a', groupId: 'g', travelResults: [] });
  assert.deepEqual(fs.calls.getAll, [MAX_MEMBERS]);
});

test('does not read member docs for a non-member', async () => {
  const fs = fakeFirestore({ 'groups/g': { memberIds: ['b'] } });
  const raw = await createRecommendationDataLoader(fs).loadRawData({ uid: 'a', groupId: 'g', travelResults: [] });
  assert.deepEqual(fs.calls.getAll, []);
  assert.deepEqual(raw.users, {});
});

function fakeStoreFirestore(failures = 0) {
  const attempts = [];
  let left = failures;
  return {
    attempts,
    collection: (c) => ({
      doc: (id) => ({
        collection: (sub) => ({
          add: async (record) => {
            attempts.push({ path: `${c}/${id}/${sub}`, record });
            if (left-- > 0) throw new Error('unavailable');
            return { id: 'new1' };
          },
        }),
      }),
    }),
  };
}

const SAVE_ARGS = { groupId: 'g', uid: 'a', request: { destination: 'Lisbon' }, data: { summary: 's' } };
const storeOptions = { delayMs: 0, serverTimestamp: () => 'TS', now: () => new Date('2026-01-02T03:04:05Z') };

test('[104-6] saveRecommendation writes the record and returns id and ISO createdAt', async () => {
  const fs = fakeStoreFirestore();
  const saved = await createRecommendationStore(fs, storeOptions).saveRecommendation(SAVE_ARGS);
  assert.deepEqual(saved, { id: 'new1', createdAt: '2026-01-02T03:04:05.000Z' });
  assert.deepEqual(fs.attempts, [
    {
      path: 'groups/g/previousRecommendations',
      record: { groupId: 'g', requestedBy: 'a', request: { destination: 'Lisbon' }, data: { summary: 's' }, createdAt: 'TS' },
    },
  ]);
});

test('[104-6] saveRecommendation retries exactly once', async () => {
  const retried = fakeStoreFirestore(1);
  await createRecommendationStore(retried, storeOptions).saveRecommendation(SAVE_ARGS);
  assert.equal(retried.attempts.length, 2);

  const failing = fakeStoreFirestore(5);
  await assert.rejects(createRecommendationStore(failing, storeOptions).saveRecommendation(SAVE_ARGS));
  assert.equal(failing.attempts.length, 2);
});

// Firestore stand-in whose previousRecommendations query records how it was built.
function fakeRecsFirestore({ docs, group, fail = false }) {
  const queries = [];
  return {
    queries,
    getAll: async () => [],
    collection: (c) => ({
      doc: (id) => ({
        path: `${c}/${id}`,
        get: async () => ({ exists: true, id, data: () => group }),
        collection: (sub) => {
          const query = { sub, id };
          queries.push(query);
          const chain = {
            orderBy: (field, dir) => Object.assign(query, { field, dir }) && chain,
            limit: (n) => Object.assign(query, { n }) && chain,
            get: async () => {
              if (fail) throw new Error('unavailable');
              return { docs: docs.map((data) => ({ data: () => data })) };
            },
          };
          return chain;
        },
      }),
    }),
  };
}

const load = (fs, uid = 'a') => createRecommendationDataLoader(fs).loadRawData({ uid, groupId: 'g', travelResults: [] });

test('[104-3] a member gets the latest saved recommendation, newest first, limit 1', async () => {
  const fs = fakeRecsFirestore({ group: { memberIds: ['a'] }, docs: [{ data: { summary: 'new' } }] });
  const raw = await load(fs);
  assert.deepEqual(raw.previousRecommendation, { groupId: 'g', data: { summary: 'new' } });
  assert.deepEqual(fs.queries, [{ sub: 'previousRecommendations', id: 'g', field: 'createdAt', dir: 'desc', n: 1 }]);
});

test('[104-3] a non-member never reads previousRecommendations', async () => {
  const fs = fakeRecsFirestore({ group: { memberIds: ['b'] }, docs: [{ data: {} }] });
  const raw = await load(fs);
  assert.equal(fs.queries.length, 0);
  assert.ok(!('previousRecommendation' in raw));
});

test('[104-3] no saved record or a failed read leaves the field out', async () => {
  assert.ok(!('previousRecommendation' in (await load(fakeRecsFirestore({ group: { memberIds: ['a'] }, docs: [] })))));
  const failing = fakeRecsFirestore({ group: { memberIds: ['a'] }, docs: [], fail: true });
  assert.ok(!('previousRecommendation' in (await load(failing))));
});
