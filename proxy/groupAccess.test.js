'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const { createGroupAccessRouter, summarizePreferences } = require('./groupAccess');

test('[502-4] group access authenticates, checks membership and returns only safe results', async (t) => {
  const docs = {
    'groups/trip': { memberIds: ['a', 'b', 'c'], members: { a: {}, b: {}, c: {} } },
    ...Object.fromEntries(['a', 'b', 'c'].map((id) => [`users/${id}`, {
      email: `${id}@example.com`, username: id, secret: 'private',
      preferences: { budgetPerPersonUsd: 600, activities: ['Hiking'], notes: 'private' },
    }])),
  };
  let reads = 0;
  const snapshot = (path) => ({ id: path.split('/')[1], data: () => docs[path] });
  const db = {
    collection: (name) => ({
      doc: (id) => ({ path: `${name}/${id}` }),
      where: (_, __, email) => ({ limit: () => ({ email }) }),
    }),
    runTransaction: (action) => action({ get: async (ref) => {
      reads++;
      return ref.path ? snapshot(ref.path) : {
        docs: Object.keys(docs).filter((path) => path.startsWith('users/') && docs[path].email === ref.email).map(snapshot),
      };
    } }),
  };
  const app = express();
  app.use('/groups', createGroupAccessRouter({
    getFirestore: async () => db,
    verifyIdToken: async (header) => {
      if (!header) throw new Error('invalid');
      return { uid: header, emailVerified: header !== 'unverified' };
    },
  }));
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const request = (path, uid) => fetch(`http://127.0.0.1:${server.address().port}/groups/trip/${path}`, {
    headers: uid ? { Authorization: uid } : {},
  });
  assert.equal((await request('invitee?email=b@example.com')).status, 401);
  assert.equal(reads, 0);
  assert.equal((await request('preferences', 'outsider')).status, 403);
  assert.equal(reads, 1); // No profile reads for outsiders.
  assert.equal((await request('preferences', 'unverified')).status, 403);
  assert.equal(reads, 1);
  assert.deepEqual(await (await request('invitee?email=b@example.com', 'a')).json(), {
    recipient: { uid: 'b', username: 'b' },
  });
  assert.deepEqual(await (await request('invitee?email=missing@example.com', 'a')).json(), { recipient: null });
  const response = await request('preferences', 'a');
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const summary = await response.json();
  assert.equal(summary.memberCount, 3);
  assert.equal(summary.fields.budgetPerPersonUsd.average, 600);
  assert.deepEqual(summary.fields.activities.counts, { Hiking: 3 });
  assert.equal(JSON.stringify(summary).includes('private'), false);
  assert.equal(JSON.stringify(summary).includes('example.com'), false);
  delete docs['groups/trip'].members.a;
  assert.equal((await request('preferences', 'a')).status, 403);
  assert.equal((await request('invitee?email=b@example.com', 'a')).status, 403);
});

test('[502-4] aggregates suppress small samples and ignore unknown or invalid preferences', () => {
  const summary = summarizePreferences([
    { budgetPerPersonUsd: 500, activities: ['Hiking', 'Hiking', 'Private text'], notes: 'secret' },
    { budgetPerPersonUsd: -1, activities: ['Hiking'], tripPace: 'Unknown' },
    undefined,
  ]);
  assert.equal(summary.respondentCount, 2);
  assert.equal(summary.fields.activities.responseCount, 2);
  assert.deepEqual(summary.fields.activities.counts, {});
  assert.equal(summary.fields.budgetPerPersonUsd.average, null);
  assert.equal(summary.fields.tripPace.responseCount, 0);
});
