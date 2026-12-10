'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fetch = require('node-fetch');
const { runSmoke, webConfig } = require('./deploymentSmoke');
const { app, setSearchVerifyIdToken, resetSearchAuth } = require('./server');

const fakeIdToken = 'smoke-test-id-token';
const fakeCustomToken = 'smoke-test-custom-token';
const reply = (status, data) => ({ status, json: async () => data });

function fixture(override = () => undefined) {
  const calls = [];
  let uid;
  return {
    calls,
    options: {
      baseUrl: 'https://smoke.example', apiKey: 'fake-web-key',
      createCustomToken: async value => { uid = value; return fakeCustomToken; },
      fetchImpl: async (target, options) => {
        calls.push({ target, options });
        assert.equal(options.redirect, 'error');
        assert.equal(options.timeout, 60000);
        const changed = await override(target, options);
        if (changed) return changed;
        if (target.includes('accounts:signInWithCustomToken')) {
          assert.deepEqual(JSON.parse(options.body), { token: fakeCustomToken, returnSecureToken: true });
          return reply(200, { idToken: fakeIdToken, localId: uid });
        }
        if (target.includes('accounts:delete')) {
          assert.deepEqual(JSON.parse(options.body), { idToken: fakeIdToken });
          return reply(200, {});
        }
        if (!options.headers?.Authorization) return reply(401, {});
        assert.equal(options.headers.Authorization, `Bearer ${fakeIdToken}`);
        return target.endsWith('?q=IND') ? reply(200, { airports: [{ code: 'IND' }] }) : reply(400, {});
      },
    },
  };
}

test('[201-8] smoke exchanges custom token, exercises real proxy routes, and deletes user', async () => {
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const localUrl = `http://127.0.0.1:${server.address().port}`;
  setSearchVerifyIdToken(async header => {
    assert.equal(header, `Bearer ${fakeIdToken}`);
    return { uid: 'smoke-user' };
  });
  const state = fixture((target, options) => target.startsWith('https://smoke.example')
    ? fetch(target.replace('https://smoke.example', localUrl), options) : undefined);
  try {
    await runSmoke(state.options);
    assert.equal(state.calls.filter(call => call.target.startsWith('https://smoke.example')).length, 14);
    assert.match(state.calls.at(-1).target, /accounts:delete/);
  } finally {
    resetSearchAuth();
    await new Promise(resolve => server.close(resolve));
  }
});

test('[502-7] smoke fails on rejected ID token and still deletes temporary user', async () => {
  const state = fixture((target, options) => target.endsWith('/hotels') && options.headers?.Authorization
    ? reply(401, {}) : undefined);
  await assert.rejects(runSmoke(state.options), /Authenticated \/hotels: expected HTTP 400, received 401/);
  assert.match(state.calls.at(-1).target, /accounts:delete/);
});

test('[201-8] smoke rejects broken airport catalog and cleans up', async () => {
  const state = fixture(target => target.endsWith('?q=IND') ? reply(200, { airports: [] }) : undefined);
  await assert.rejects(runSmoke(state.options), /missing IND/);
  assert.match(state.calls.at(-1).target, /accounts:delete/);
});

test('[201-8] smoke blocks promotion when cleanup fails', async () => {
  const state = fixture(target => target.includes('accounts:delete') ? reply(403, {}) : undefined);
  await assert.rejects(runSmoke(state.options), /Smoke user cleanup: expected HTTP 200, received 403/);
});

test('[502-7] sign-in and network failures do not expose upstream secrets', async () => {
  const state = fixture(() => reply(403, { error: 'secret-details' }));
  await assert.rejects(runSmoke(state.options), { message: 'Firebase sign-in: expected HTTP 200, received 403.' });
  assert.equal(state.calls.length, 1);
  state.options.fetchImpl = async () => { throw new Error('secret-key-and-token'); };
  await assert.rejects(runSmoke(state.options), { message: 'Firebase sign-in: network request failed.' });
});

test('[201-8] reads only matching Firebase web configuration', () => {
  const source = `static const FirebaseOptions android = FirebaseOptions(apiKey: 'android');
    static const FirebaseOptions web = FirebaseOptions(apiKey: 'web', projectId: 'project');`;
  assert.equal(webConfig(source, 'project'), 'web');
  assert.throws(() => webConfig(source, 'wrong'), /different project/);
  assert.throws(() => webConfig('', 'project'), /missing/);
});
