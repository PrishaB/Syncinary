'use strict';

const { MAX_MEMBERS } = require('./llmDataFilter');

/**
 * Builds the `rawData` bundle for `llmDataFilter.buildRecommendationPayload`
 * from Firestore (`groups/{id}`, `users/{uid}`). `firestore` is injected so
 * tests need no Firebase.
 *
 * Only the group doc is read for a non-member; the filter still makes the
 * final membership decision.
 */
function createRecommendationDataLoader(firestore) {
  /** Latest saved recommendation for the group, stamped with `groupId`. Any failure yields `undefined`. */
  async function loadLatestRecommendation(groupId) {
    try {
      const snap = await firestore
        .collection('groups')
        .doc(groupId)
        .collection('previousRecommendations')
        .orderBy('createdAt', 'desc')
        .limit(1)
        .get();
      const doc = snap.docs[0];
      return doc ? { groupId, data: doc.data().data } : undefined;
    } catch {
      return undefined;
    }
  }

  /**
   * @param {{uid: string, groupId: string, travelResults: object[]}} args
   * @returns {Promise<object>} rawData for the filter
   */
  async function loadRawData({ uid, groupId, travelResults }) {
    const groupSnap = await firestore.collection('groups').doc(groupId).get();
    if (!groupSnap.exists) return { groups: {}, users: {}, previousSearches: [], travelResults: [] };

    const group = groupSnap.data();
    const memberIds = Array.isArray(group.memberIds) ? group.memberIds : [];

    const users = {};
    if (memberIds.includes(uid)) {
      const refs = memberIds.slice(0, MAX_MEMBERS).map((id) => firestore.collection('users').doc(id));
      for (const snap of refs.length ? await firestore.getAll(...refs) : []) {
        if (snap.exists) users[snap.id] = snap.data();
      }
    }

    const previousRecommendation = memberIds.includes(uid) ? await loadLatestRecommendation(groupId) : undefined;

    return {
      groups: { [groupId]: group },
      users,
      // No searches collection exists yet; read groups/{groupId}/searches here once it does.
      previousSearches: [],
      // The client's own fresh results; the filter drops any not stamped with this groupId.
      travelResults: travelResults.map((result) => ({ ...result, groupId })),
      ...(previousRecommendation && { previousRecommendation }),
    };
  }

  return { loadRawData };
}

const RETRY_DELAY_MS = 200;

/**
 * Writes validated recommendations to `groups/{groupId}/previousRecommendations`.
 * `firestore` is injected; the options exist for tests.
 */
function createRecommendationStore(
  firestore,
  {
    delayMs = RETRY_DELAY_MS,
    now = () => new Date(),
    serverTimestamp = () => require('firebase-admin/firestore').FieldValue.serverTimestamp(),
  } = {}
) {
  /**
   * Retries once: the Gemini call is already paid for, so one transient
   * Firestore error shouldn't waste it. Throws if the retry fails too.
   *
   * @param {{groupId: string, uid: string, request: object, data: object}} args
   * @returns {Promise<{id: string, createdAt: string}>} `createdAt` is ISO
   */
  async function saveRecommendation({ groupId, uid, request, data }) {
    const collection = firestore.collection('groups').doc(groupId).collection('previousRecommendations');
    const createdAt = now().toISOString();
    const record = { groupId, requestedBy: uid, request, data, createdAt: serverTimestamp() };
    try {
      return { id: (await collection.add(record)).id, createdAt };
    } catch {
      await new Promise((resolve) => setTimeout(resolve, delayMs));
      return { id: (await collection.add(record)).id, createdAt };
    }
  }

  return { saveRecommendation };
}

module.exports = { createRecommendationDataLoader, createRecommendationStore };
