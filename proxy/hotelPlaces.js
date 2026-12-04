const express = require('express');
const fetch = require('node-fetch');

// Google Places supplies hotel names, addresses and coordinates. Rates and
// availability still come from the date-aware Google Hotels search.
function createHotelPlaceRouter({ apiKey = process.env.GOOGLE_MAPS_API_KEY, fetchImpl = fetch } = {}) {
  const router = express.Router();
  router.get('/', async (req, res) => {
    res.set('Cache-Control', 'no-store');
    const query = typeof req.query.q === 'string' ? req.query.q.trim() : '';
    if (query.length < 2 || query.length > 300) {
      return res.status(400).json({ error: 'Enter a hotel name or destination (2–300 characters).' });
    }
    if (!apiKey) return res.status(503).json({ error: 'Hotel suggestions are not configured.' });
    try {
      const response = await fetchImpl('https://places.googleapis.com/v1/places:searchText', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': apiKey,
          'X-Goog-FieldMask': 'places.id,places.displayName,places.formattedAddress,places.location,places.attributions',
        },
        body: JSON.stringify({ textQuery: `hotels ${query}`, includedType: 'lodging',
          strictTypeFiltering: true, pageSize: 10, languageCode: 'en' }),
        timeout: 8000,
      });
      if (!response.ok) throw new Error('Hotel lookup failed');
      const data = await response.json();
      if (data.error || (data.places !== undefined && !Array.isArray(data.places))) {
        throw new Error('Invalid hotel response');
      }
      const hotels = [];
      const seen = new Set();
      for (const place of data.places || []) {
        const name = place?.displayName?.text;
        const { latitude, longitude } = place?.location || {};
        if (typeof name !== 'string' || !name.trim() ||
            !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
            Math.abs(latitude) > 90 || Math.abs(longitude) > 180) continue;
        const id = place.id || `${name}:${latitude}:${longitude}`;
        if (seen.has(id)) continue;
        seen.add(id);
        hotels.push({ name, address: typeof place.formattedAddress === 'string' ? place.formattedAddress : '',
          latitude, longitude,
          attributions: (Array.isArray(place.attributions) ? place.attributions : [])
            .filter(a => typeof a?.provider === 'string').map(a => a.provider) });
      }
      return res.json({ hotels, source: 'Google Maps' });
    } catch {
      return res.status(502).json({ error: 'Hotel suggestions are unavailable. Please try again.' });
    }
  });
  return router;
}

module.exports = { createHotelPlaceRouter };
