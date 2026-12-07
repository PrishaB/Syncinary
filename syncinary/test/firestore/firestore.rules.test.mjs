import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { arrayUnion, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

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
});

test('[502-4] a joiner cannot self-assign admin but can join as a user', async () => {
  const membership = (role) => ({
    memberIds: arrayUnion('joiner'),
    'members.joiner': { role },
  });
  await assertFails(updateDoc(group('joiner'), membership('admin')));
  await assertSucceeds(updateDoc(group('joiner'), membership('user')));
});
