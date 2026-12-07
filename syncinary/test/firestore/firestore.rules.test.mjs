import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { arrayUnion, collection, doc, getDoc, getDocs, query, where, setDoc, updateDoc, writeBatch } from 'firebase/firestore';

let env;
const group = (uid) => doc(env.authenticatedContext(uid).firestore(), 'groups/trip');

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-syncinary',
    firestore: {
      rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'groups/trip'), {
      name: 'Trip',
      memberIds: ['owner', 'member'],
      members: { owner: { role: 'admin' }, member: { role: 'user' } },
    });
    await setDoc(doc(context.firestore(), 'users/owner'), { email: 'owner@example.com' });
  });
});

after(async () => { await env?.cleanup(); });

test('[502-4] a member can read a group but a non-member cannot', async () => {
  await assertSucceeds(getDoc(group('member')));
  await assertFails(getDoc(group('outsider')));
});

for (const [field, change] of Object.entries({
  members: { memberIds: arrayUnion('outsider'), 'members.outsider': { role: 'user' } },
  role: { 'members.member.role': 'admin' },
  name: { name: 'Renamed trip' },
})) {
  test(`[502-4] a member cannot edit ${field} but an admin can`, async () => {
    await assertFails(updateDoc(group('member'), change));
    await assertSucceeds(updateDoc(group('owner'), change));
  });
}

test('[502-4] only the owner can read their user document', async () => {
  await assertSucceeds(getDoc(doc(env.authenticatedContext('owner').firestore(), 'users/owner')));
  await assertFails(getDoc(doc(env.authenticatedContext('member').firestore(), 'users/owner')));
  await assertFails(getDocs(query(collection(env.authenticatedContext('member').firestore(), 'users'), where('email', '==', 'owner@example.com'))));
});

const dbFor = (uid) => env.authenticatedContext(uid, { email: `${uid}@example.com` }).firestore();
const inviteData = (overrides = {}) => ({
  groupId: 'trip', senderUid: 'owner', recipientUid: 'joiner',
  recipientEmail: 'joiner@example.com', role: 'admin', status: 'pending', ...overrides,
});

function acceptAdminInvite(uid = 'joiner', consume = true) {
  const db = dbFor(uid);
  const batch = writeBatch(db);
  batch.update(doc(db, 'groups/trip'), {
    memberIds: arrayUnion(uid),
    [`members.${uid}`]: { role: 'admin', inviteId: 'invitation' },
  });
  if (consume) batch.delete(doc(db, 'invites/invitation'));
  return batch.commit();
}

test('[502-4] an admin invitation can be accepted atomically by its recipient', async () => {
  await assertSucceeds(setDoc(doc(dbFor('owner'), 'invites/invitation'), inviteData()));
  await assertFails(acceptAdminInvite('joiner', false));
  await assertSucceeds(acceptAdminInvite());
  await assertSucceeds(getDoc(doc(dbFor('joiner'), 'groups/trip')));
  await env.withSecurityRulesDisabled(async (context) => {
    const { strict: assert } = await import('node:assert');
    assert.equal((await getDoc(doc(context.firestore(), 'invites/invitation'))).exists(), false);
  });
});

test('[502-4] a member may invite a user but cannot issue an admin invitation', async () => {
  const ref = doc(dbFor('member'), 'invites/invitation');
  await assertFails(setDoc(ref, inviteData({ senderUid: 'member' })));
  await assertSucceeds(setDoc(ref, inviteData({ senderUid: 'member', role: 'user' })));
  await assertFails(acceptAdminInvite());
});

for (const [name, overrides] of Object.entries({
  'another recipient': { recipientUid: 'other', recipientEmail: 'other@example.com' },
  'another group': { groupId: 'other' },
  'a non-pending invite': { status: 'declined' },
  'a non-admin sender': { senderUid: 'member' },
})) {
  test(`[502-4] admin membership rejects ${name}`, async () => {
    await env.withSecurityRulesDisabled((context) =>
      setDoc(doc(context.firestore(), 'invites/invitation'), inviteData(overrides)));
    await assertFails(acceptAdminInvite());
  });
}

test('[502-4] a joiner cannot self-assign admin but can join as a user', async () => {
  const membership = (role) => ({
    memberIds: arrayUnion('joiner'),
    'members.joiner': { role },
  });
  await assertFails(updateDoc(group('joiner'), membership('admin')));
  await assertSucceeds(updateDoc(group('joiner'), membership('user')));
});
