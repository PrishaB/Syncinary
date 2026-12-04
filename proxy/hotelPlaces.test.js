const { test } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const fetch = require('node-fetch');
const { createHotelPlaceRouter } = require('./hotelPlaces');

async function withServer(options, run) {
  const app = express();
  app.use('/hotel-places', createHotelPlaceRouter(options));
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  try { await run(`http://127.0.0.1:${server.address().port}/hotel-places`); }
  finally { await new Promise(resolve => server.close(resolve)); }
}

test('[201-6] hotel place lookup validates inputs and missing configuration', async () => {
  await withServer({ apiKey: '' }, async url => {
    for (const query of ['', 'a', 'a'.repeat(301)]) {
      assert.equal((await fetch(`${url}?q=${query}`)).status, 400);
    }
    assert.equal((await fetch(`${url}?q[]=Paris`)).status, 400);
    assert.equal((await fetch(`${url}?q=Paris`)).status, 503);
  });
});

test('[202-2] hotel suggestions request Google lodging with coordinates and filter bad results', async () => {
  const place = { id: 'hotel-1', displayName: { text: 'Test Hotel' }, formattedAddress: 'Paris',
    location: { latitude: 48.86, longitude: 2.34 }, attributions: [{ provider: 'Provider' }], secret: 'omit' };
  await withServer({ apiKey: 'test-key', fetchImpl: async (url, options) => {
    assert.equal(url, 'https://places.googleapis.com/v1/places:searchText');
    assert.equal(options.headers['X-Goog-Api-Key'], 'test-key');
    assert.match(options.headers['X-Goog-FieldMask'], /places.location/);
    assert.deepEqual(JSON.parse(options.body), { textQuery: 'hotels Paris', includedType: 'lodging',
      strictTypeFiltering: true, pageSize: 10, languageCode: 'en' });
    return { ok: true, json: async () => ({ places: [place, place, null,
      { ...place, id: 'invalid', location: { latitude: 91, longitude: 2 } },
      { ...place, id: 'missing', location: null }] }) };
  } }, async url => {
    const response = await fetch(`${url}?q=%20Paris%20`);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), { source: 'Google Maps', hotels: [{ name: 'Test Hotel',
      address: 'Paris', latitude: 48.86, longitude: 2.34, attributions: ['Provider'] }] });
  });
});

test('[201-5] hotel place empty responses work and failures never expose credentials', async () => {
  await withServer({ apiKey: 'test-key', fetchImpl: async () => ({ ok: true, json: async () => ({}) }) }, async url => {
    assert.deepEqual((await (await fetch(`${url}?q=Paris`)).json()).hotels, []);
  });
  for (const fetchImpl of [
    async () => { throw new Error('secret-key'); },
    async () => ({ ok: false }),
    async () => ({ ok: true, json: async () => ({ error: 'secret-key' }) }),
    async () => ({ ok: true, json: async () => ({ places: {} }) }),
  ]) {
    await withServer({ apiKey: 'secret-key', fetchImpl }, async url => {
      const response = await fetch(`${url}?q=Paris`);
      assert.equal(response.status, 502);
      assert.ok(!(await response.text()).includes('secret-key'));
    });
  }
});
