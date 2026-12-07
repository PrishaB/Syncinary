'use strict';

const { rateLimit, MemoryStore } = require('express-rate-limit');

// Every search route spends the team's paid SerpApi and Google quota, so only
// signed-in users may call them, and each user only so often (#155). The chain
// runs a per-IP limit first (before any token work, so floods of bad tokens are
// cheap to refuse), then verifies the Firebase ID token, then a per-user limit.
// In-memory counters are per instance: with N instances the cap is up to N times.
const SEARCH_RATE_WINDOW_MS = 60 * 1000;
const SEARCH_IP_LIMIT = 300;
const SEARCH_USER_LIMIT = 60;

const defaultVerifyIdToken = (header) =>
  require('./firebaseAdmin').verifyIdTokenFromHeader(header);

/**
 * @param {{getVerifyIdToken?: () => (header: string|undefined) => Promise<{uid: string}>}} [deps]
 *   Looked up per request so tests can swap the verifier after the app is built.
 * @returns {{middleware: import('express').RequestHandler[], reset: () => void}}
 */
function createSearchGuard({ getVerifyIdToken = () => defaultVerifyIdToken } = {}) {
  const ipStore = new MemoryStore();
  const userStore = new MemoryStore();
  const options = {
    windowMs: SEARCH_RATE_WINDOW_MS,
    standardHeaders: 'draft-8',
    legacyHeaders: false,
    handler: (req, res) => res.status(429).json({ error: 'rate_limited' }),
  };
  const ipLimiter = rateLimit({ ...options, limit: SEARCH_IP_LIMIT, store: ipStore });
  const authenticate = async (req, res, next) => {
    try {
      ({ uid: res.locals.uid } = await getVerifyIdToken()(req.get('Authorization')));
    } catch {
      // Never echo why: a missing, expired and forged token all look the same.
      return res.status(401).json({ error: 'unauthenticated' });
    }
    if (typeof res.locals.uid !== 'string' || !res.locals.uid) {
      return res.status(401).json({ error: 'unauthenticated' });
    }
    return next();
  };
  const userLimiter = rateLimit({
    ...options,
    limit: SEARCH_USER_LIMIT,
    store: userStore,
    keyGenerator: (req, res) => res.locals.uid,
  });
  return {
    middleware: [ipLimiter, authenticate, userLimiter],
    reset() {
      ipStore.resetAll();
      userStore.resetAll();
    },
  };
}

module.exports = { createSearchGuard, SEARCH_IP_LIMIT, SEARCH_USER_LIMIT };
