const express = require('express');
const fetch = require('node-fetch');

// City autocomplete for hotel search. Property locations are resolved separately
// after the user chooses a hotel; a city's centre is not a hotel location.
function createCityRouter({ apiKey = process.env.GOOGLE_MAPS_API_KEY, fetchImpl = fetch } = {}) {
  const router = express.Router();
  router.get('/', async (req, res) => {
    res.set('Cache-Control', 'no-store');
    const query = typeof req.query.q === 'string' ? req.query.q.trim() : '';
    if (query.length < 2 || query.length > 300) {
      return res.status(400).json({ error: 'Enter a city (2–300 characters).' });
    }
    if (!apiKey) return res.status(503).json({ error: 'City suggestions are not configured.' });
    try {
      const response = await fetchImpl('https://places.googleapis.com/v1/places:autocomplete', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': apiKey,
          'X-Goog-FieldMask': 'suggestions.placePrediction.text.text',
        },
        body: JSON.stringify({ input: query, includedPrimaryTypes: ['(cities)'], languageCode: 'en' }),
        timeout: 8000,
      });
      if (!response.ok) throw new Error('City lookup failed');
      const data = await response.json();
      if (data.error || (data.suggestions !== undefined && !Array.isArray(data.suggestions))) {
        throw new Error('Invalid city response');
      }
      const cities = [...new Set((data.suggestions || [])
        .map(suggestion => suggestion?.placePrediction?.text?.text)
        .filter(text => typeof text === 'string' && text.trim())
        .map(text => text.trim()))].slice(0, 5);
      return res.json({ cities, source: 'Google Maps' });
    } catch {
      return res.status(502).json({ error: 'City suggestions are unavailable. Please try again.' });
    }
  });
  return router;
}

module.exports = { createCityRouter };
