'use strict';

const { readFileSync } = require('node:fs');
const { randomUUID } = require('node:crypto');
const path = require('node:path');
const fetch = require('node-fetch');

class SmokeError extends Error {}

// Read only the web options: other platforms may use a different API key.
function webConfig(source, projectId) {
  const block = source.match(/static\s+const\s+FirebaseOptions\s+web\s*=\s*FirebaseOptions\s*\(([\s\S]*?)\);/)?.[1];
  const field = name => block?.match(new RegExp(`${name}\\s*:\\s*['"]([^'"]+)['"]`))?.[1];
  if (!field('apiKey') || field('projectId') !== projectId) {
    throw new SmokeError('Firebase web configuration is missing or belongs to a different project.');
  }
  return field('apiKey');
}

async function runSmoke({ baseUrl, apiKey, createCustomToken, fetchImpl = fetch }) {
  const url = new URL(baseUrl);
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash || url.pathname !== '/') {
    throw new SmokeError('Smoke URL must be an HTTPS origin.');
  }
  const uid = `deployment-smoke-${randomUUID()}`;
  let idToken;
  // Do not log upstream bodies, URLs containing keys, or SDK errors containing tokens.
  async function request(target, options, expected, label) {
    let response;
    try {
      response = await fetchImpl(target, { ...options, timeout: 60000, redirect: 'error' });
    } catch {
      throw new SmokeError(`${label}: network request failed.`);
    }
    if (response.status !== expected) {
      throw new SmokeError(`${label}: expected HTTP ${expected}, received ${response.status}.`);
    }
    return response;
  }
  const authUrl = action => `https://identitytoolkit.googleapis.com/v1/accounts:${action}?key=${encodeURIComponent(apiKey)}`;
  const post = body => ({ method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  try {
    let customToken;
    try {
      customToken = await createCustomToken(uid);
    } catch {
      throw new SmokeError('Could not sign Firebase custom token. Check the deployment service-account credentials.');
    }
    const signIn = await request(authUrl('signInWithCustomToken'),
      post({ token: customToken, returnSecureToken: true }), 200, 'Firebase sign-in');
    let session;
    try { session = await signIn.json(); } catch { throw new SmokeError('Firebase sign-in returned invalid JSON.'); }
    idToken = session.idToken;
    if (typeof idToken !== 'string' || !idToken || session.localId !== uid) {
      throw new SmokeError('Firebase sign-in did not return the expected user and ID token.');
    }
    const authenticated = { headers: { Authorization: `Bearer ${idToken}` } };
    for (const route of ['/hotels', '/flights', '/airports', '/cities', '/hotel-places', '/places']) {
      await request(`${url.origin}${route}`, {}, 401, `Unauthenticated ${route}`);
      // Missing parameters exercise auth and routing without spending upstream quota.
      await request(`${url.origin}${route}`, authenticated, 400, `Authenticated ${route}`);
    }
    const airports = await request(`${url.origin}/airports?q=IND`, authenticated, 200, 'Airport catalog');
    let data;
    try { data = await airports.json(); } catch { throw new SmokeError('Airport catalog returned invalid JSON.'); }
    if (!Array.isArray(data.airports) || !data.airports.some(airport => airport.code === 'IND')) {
      throw new SmokeError('Airport catalog response is missing IND.');
    }
    await request(`${url.origin}/recommendations`, post({}), 401, 'Unauthenticated recommendations');
  } finally {
    if (typeof idToken === 'string' && idToken) {
      // Firebase's client delete endpoint needs only the freshly issued ID token;
      // no extra Firebase Auth admin IAM role or permanent test account is needed.
      await request(authUrl('delete'), post({ idToken }), 200, 'Smoke user cleanup');
    }
  }
}

async function main() {
  const { initializeApp, cert, deleteApp } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  const projectId = process.env.GOOGLE_CLOUD_PROJECT;
  const apiKey = webConfig(readFileSync(path.join(__dirname, '../syncinary/lib/firebase_options.dart'), 'utf8'), projectId);
  const credentials = JSON.parse(readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS, 'utf8'));
  if (credentials.type !== 'service_account' || credentials.project_id !== projectId) {
    throw new SmokeError('Deployment requires service-account credentials for the Firebase project.');
  }
  const app = initializeApp({ credential: cert(credentials), projectId });
  try {
    await runSmoke({ baseUrl: process.argv[2], apiKey, createCustomToken: uid => getAuth(app).createCustomToken(uid) });
    console.log('Authenticated proxy smoke checks and temporary user cleanup passed.');
  } finally {
    await deleteApp(app);
  }
}

if (require.main === module) {
  main().catch(error => {
    // Avoid exposing secrets in unexpected SDK/file/network error messages.
    if (error instanceof SmokeError) console.error(error.message);
    console.error('Proxy smoke checks failed. Check Firebase credentials/API-key restrictions, proxy authentication, and route configuration. Production promotion was blocked.');
    process.exitCode = 1;
  });
}

module.exports = { webConfig, runSmoke };
