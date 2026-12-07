'use strict';

const express = require('express');
const { rateLimit } = require('express-rate-limit');

// Keep this allowlist aligned with userPreferenceFields in the Flutter model.
const fields = {
  budgetPerPersonUsd: null,
  activities: ['Hiking', 'Beaches', 'Museums & culture', 'Food & dining', 'Shopping', 'Nightlife', 'Wildlife', 'Adventure'],
  dietaryNeeds: ['Vegetarian', 'Vegan', 'Gluten-free', 'Dairy-free', 'Halal', 'Kosher', 'Nut-free'],
  tripPace: ['Relaxed', 'Balanced', 'Busy'],
};

function summarizePreferences(members) {
  const respondents = new Set();
  const summaries = {};
  for (const [id, options] of Object.entries(fields)) {
    let responseCount = 0;
    let average = 0;
    const counts = {};
    members.forEach((preferences, index) => {
      const value = preferences?.[id];
      if (!options) {
        if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) return;
        average += (value - average) / ++responseCount;
      } else {
        const values = id === 'tripPace' ? [value] : Array.isArray(value) ? value : [];
        const selected = new Set(values.filter((item) => options.includes(item)));
        if (!selected.size) return;
        responseCount++;
        for (const item of selected) counts[item] = (counts[item] || 0) + 1;
      }
      respondents.add(index);
    });
    summaries[id] = {
      responseCount,
      average: responseCount >= 3 && !options ? average : null,
      counts: responseCount >= 3 ? counts : {},
    };
  }
  return { memberCount: members.length, respondentCount: respondents.size, fields: summaries };
}

function createGroupAccessRouter({
  verifyIdToken = (header) => require('./firebaseAdmin').verifyIdTokenFromHeader(header),
  getFirestore = () => require('./firebaseAdmin').getFirestore(),
} = {}) {
  const router = express.Router();
  router.use(rateLimit({ windowMs: 60000, limit: 120, standardHeaders: 'draft-8', legacyHeaders: false }));
  router.use(async (req, res, next) => {
    try {
      res.locals.user = await verifyIdToken(req.get('Authorization'));
      return next();
    } catch {
      return res.status(401).json({ error: 'unauthenticated' });
    }
  });
  router.get('/:groupId/:operation', async (req, res) => {
    const { groupId, operation } = req.params;
    if (!groupId || groupId.includes('/') || groupId.length > 128 ||
        !['invitee', 'preferences'].includes(operation)) {
      return res.status(400).json({ error: 'invalid_input' });
    }
    const email = req.query.email;
    if (operation === 'invitee' && (typeof email !== 'string' || email.length > 254 || !email.includes('@'))) {
      return res.status(400).json({ error: 'invalid_input' });
    }
    if (operation === 'preferences' && res.locals.user.emailVerified !== true) {
      return res.status(403).json({ error: 'forbidden' });
    }
    try {
      const db = await getFirestore();
      // Transaction retries if membership changes while private data is read.
      const result = await db.runTransaction(async (tx) => {
        const group = (await tx.get(db.collection('groups').doc(groupId))).data();
        const uid = res.locals.user.uid;
        if (!group?.memberIds?.includes(uid) || !group.members?.[uid]) return null;
        if (operation === 'invitee') {
          const matches = await tx.get(db.collection('users').where('email', '==', email.trim().toLowerCase()).limit(1));
          const match = matches.docs[0];
          // Return only the fields needed for invitations, never preferences.
          return { recipient: match ? { uid: match.id, username: match.data().username || email } : null };
        }
        const ids = [...new Set(group.memberIds)].filter((id) => Object.hasOwn(group.members, id));
        const documents = await Promise.all(ids.map((id) => tx.get(db.collection('users').doc(id))));
        return summarizePreferences(documents.map((document) => document.data()?.preferences));
      });
      if (result === null) return res.status(403).json({ error: 'forbidden' });
      res.set('Cache-Control', 'no-store');
      return res.json(result);
    } catch {
      return res.status(503).json({ error: 'unavailable' });
    }
  });
  return router;
}

module.exports = { createGroupAccessRouter, summarizePreferences };
