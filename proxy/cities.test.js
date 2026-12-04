const { test } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const fetch = require('node-fetch');
const { createCityRouter } = require('./cities');

async function withServer(options, run) {
  const app = express();
  app.use('/cities', createCityRouter(options));
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  try { await run(`http://127.0.0.1:${server.address().port}/cities`); }
  finally { await new Promise(resolve => server.close(resolve)); }
}

test('[201-1] hotel destination autocomplete requests cities and preserves region labels', async () => {
  const city = text => ({ placePrediction: { text: { text } } });
  await withServer({ apiKey: 'test-key', fetchImpl: async (url, options) => {
    assert.equal(url, 'https://places.googleapis.com/v1/places:autocomplete');
    assert.equal(options.headers['X-Goog-Api-Key'], 'test-key');
    assert.equal(options.headers['X-Goog-FieldMask'], 'suggestions.placePrediction.text.text');
    assert.deepEqual(JSON.parse(options.body), {
      input: 'Colum', includedPrimaryTypes: ['(cities)'], languageCode: 'en',
    });
    return { ok: true, json: async () => ({ suggestions: [
      city('Columbus, OH, USA'), city('Columbus, IN, USA'), city('Columbus, OH, USA'),
      null, city(''), city(123), { queryPrediction: { text: { text: 'Hotels in Columbus' } } },
    ] }) };
  } }, async url => {
    const response = await fetch(`${url}?q=%20Colum%20`);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), { cities: ['Columbus, OH, USA', 'Columbus, IN, USA'], source: 'Google Maps' });
  });
});

test('[201-6] city suggestions validate input before calling Google', async () => {
  await withServer({ apiKey: '', fetchImpl: async () => { throw new Error('No request expected'); } }, async url => {
    for (const query of ['', 'a', 'a'.repeat(301)]) {
      assert.equal((await fetch(`${url}?q=${query}`)).status, 400);
    }
    assert.equal((await fetch(`${url}?q[]=Paris`)).status, 400);
    assert.equal((await fetch(`${url}?q=Paris`)).status, 503);
  });
});

test('[201-5] city lookup handles empty results and hides upstream errors', async () => {
  await withServer({ apiKey: 'test-key', fetchImpl: async () => ({ ok: true, json: async () => ({}) }) }, async url => {
    assert.deepEqual((await (await fetch(`${url}?q=Paris`)).json()).cities, []);
  });
  for (const fetchImpl of [
    async () => { throw new Error('secret-key'); },
    async () => ({ ok: false }),
    async () => ({ ok: true, json: async () => ({ error: 'secret-key' }) }),
    async () => ({ ok: true, json: async () => ({ suggestions: {} }) }),
  ]) {
    await withServer({ apiKey: 'secret-key', fetchImpl }, async url => {
      const response = await fetch(`${url}?q=Paris`);
      assert.equal(response.status, 502);
      assert.ok(!(await response.text()).includes('secret-key'));
    });
  }
});
