// Firestore security rules tests (Firebase Emulator Suite).
//   cd firebase && npm install && npm run test:rules
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Bytes, deleteDoc, doc, getDoc, serverTimestamp, setDoc, Timestamp, updateDoc } from 'firebase/firestore';

const ALICE = 'alice';
const DEV = '11111111-2222-4333-8444-555555555555';
const REC = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const VAULT = '99999999-8888-4777-8666-555555555555';
const payload = Bytes.fromUint8Array(new Uint8Array(64).fill(7));

let env;

// Sessions are device-bound: tokens carry the device id as `did`.
const db = (uid, verified = true, did = DEV) =>
  uid
    ? env.authenticatedContext(uid, { email_verified: verified, ...(did ? { did } : {}) }).firestore()
    : env.unauthenticatedContext().firestore();

const record = (rev, extra = {}) => ({
  kind: 'item',
  v: 1,
  payload,
  rev,
  deleted: false,
  kg: 1,
  createdAt: Timestamp.fromMillis(1_700_000_000_000),
  updatedAt: serverTimestamp(),
  deviceId: DEV,
  ...extra,
});

const keys = (extra = {}) => ({
  vaultId: VAULT,
  kdf: { alg: 'argon2id13', ops: 3, memKiB: 65536, salt: 'AAAAAAAAAAAAAAAAAAAAAA==' },
  wrappedVek: 'x'.repeat(100),
  cryptoVersion: 1,
  keyGeneration: 1,
  updatedAt: '2026-11-26T00:00:00.000Z',
  serverUpdatedAt: serverTimestamp(),
  ...extra,
});

const device = (extra = {}) => ({
  name: 'Pixel',
  platform: 'android',
  osVersion: 'Android 16',
  model: 'Google Pixel',
  createdAt: serverTimestamp(),
  lastActiveAt: serverTimestamp(),
  signPublicKey: 'A'.repeat(44),
  kxPublicKey: 'B'.repeat(44),
  registrationSignature: 'C'.repeat(88),
  revoked: false,
  ...extra,
});

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-citadel',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(() => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await setDoc(doc(db(ALICE), `users/${ALICE}/devices/${DEV}`), device());
});

describe('access control', () => {
  test('unauthenticated users can read nothing', async () => {
    await assertFails(getDoc(doc(db(null), `users/${ALICE}/records/${REC}`)));
  });
  test('users cannot read or write another user\'s data', async () => {
    await assertFails(getDoc(doc(db('mallory'), `users/${ALICE}/records/${REC}`)));
    await assertFails(setDoc(doc(db('mallory'), `users/${ALICE}/records/${REC}`), record(1)));
    await assertFails(getDoc(doc(db('mallory'), `users/${ALICE}/meta/keys`)));
    await assertFails(getDoc(doc(db('mallory'), `users/${ALICE}/devices/${DEV}`)));
  });
  test('accounts pending deletion are locked out of their data', async () => {
    const locked = env.authenticatedContext(ALICE, { email_verified: true, pendingDeletion: true, did: DEV }).firestore();
    await assertFails(getDoc(doc(locked, `users/${ALICE}/records/${REC}`)));
    await assertFails(setDoc(doc(locked, `users/${ALICE}/records/${REC}`), record(1)));
    await assertFails(getDoc(doc(locked, `users/${ALICE}/meta/keys`)));
  });
  test('unverified email is rejected', async () => {
    await assertFails(getDoc(doc(db(ALICE, false), `users/${ALICE}/records/${REC}`)));
  });
  test('server-only sign-in code store (_otp) is unreachable from clients', async () => {
    await assertFails(getDoc(doc(db(ALICE), '_otp/somekey')));
    await assertFails(setDoc(doc(db(ALICE), '_otp/somekey'), { hash: 'x' }));
    await assertFails(getDoc(doc(db(null), '_otp/somekey')));
  });
  test('unknown collections are denied by default', async () => {
    await assertFails(setDoc(doc(db(ALICE), 'anything/else'), { a: 1 }));
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/other/x`), { a: 1 }));
  });
});

describe('records', () => {
  test('owner can create rev 1 and then only advance by one', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/records/${REC}`);
    await assertFails(setDoc(ref, record(2)));
    await assertSucceeds(setDoc(ref, record(1)));
    await assertSucceeds(getDoc(ref));
    await assertFails(setDoc(ref, record(3)));
    await assertFails(setDoc(ref, record(1)));
    await assertSucceeds(setDoc(ref, record(2)));
  });
  test('schema is enforced', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/records/${REC}`);
    await assertFails(setDoc(ref, record(1, { plaintextName: 'GitHub' })));
    await assertFails(setDoc(ref, record(1, { kind: 'secret' })));
    await assertFails(setDoc(ref, record(1, { payload: 'not-bytes' })));
    await assertFails(setDoc(ref, record(1, { updatedAt: Timestamp.fromMillis(0) })));
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/records/not-a-uuid`), record(1)));
  });
  test('payload size is bounded', async () => {
    const big = Bytes.fromUint8Array(new Uint8Array(1_000_001));
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/records/${REC}`), record(1, { payload: big })));
  });
  test('tombstones must not carry a payload', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/records/${REC}`);
    await assertSucceeds(setDoc(ref, record(1)));
    await assertFails(setDoc(ref, record(2, { deleted: true })));
    await assertSucceeds(setDoc(ref, record(2, { deleted: true, payload: null })));
  });
  test('kind and createdAt are immutable', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/records/${REC}`);
    await assertSucceeds(setDoc(ref, record(1)));
    await assertFails(setDoc(ref, record(2, { kind: 'folder' })));
    await assertFails(setDoc(ref, record(2, { createdAt: Timestamp.fromMillis(1) })));
  });
  test('revoked or unregistered devices cannot write', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/records/${REC}`);
    await assertFails(setDoc(ref, record(1, { deviceId: '00000000-0000-4000-8000-000000000000' })));
    await updateDoc(doc(db(ALICE), `users/${ALICE}/devices/${DEV}`), { revoked: true, revokedAt: serverTimestamp() });
    await assertFails(setDoc(ref, record(1)));
  });
});

describe('key material', () => {
  test('valid key material can be written and read by the owner', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/meta/keys`);
    await assertSucceeds(setDoc(ref, keys()));
    await assertSucceeds(getDoc(ref));
  });
  test('KDF downgrade and generation rollback are rejected', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/meta/keys`);
    await assertFails(setDoc(ref, keys({ kdf: { alg: 'argon2id13', ops: 1, memKiB: 1024, salt: 'AA==' } })));
    await assertSucceeds(setDoc(ref, keys({ keyGeneration: 2 })));
    await assertFails(setDoc(ref, keys({ keyGeneration: 1 })));
    await assertFails(setDoc(ref, keys({ keyGeneration: 2, vaultId: '12345678-1234-4234-8234-123456789012' })));
  });
  test('only the "keys" document exists under meta', async () => {
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/meta/other`), keys()));
  });
});

describe('devices', () => {
  test('identity keys are immutable and revocation is one-way', async () => {
    const ref = doc(db(ALICE), `users/${ALICE}/devices/${DEV}`);
    await assertSucceeds(updateDoc(ref, { name: 'My phone' }));
    await assertFails(updateDoc(ref, { signPublicKey: 'Z'.repeat(44) }));
    await assertSucceeds(updateDoc(ref, { revoked: true, revokedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { revoked: false }));
  });
  test('a new device cannot be created already-revoked-false-bypass or with bad keys', async () => {
    const other = '22222222-3333-4444-8555-666666666666';
    const otherSession = db(ALICE, true, other);
    await assertFails(setDoc(doc(otherSession, `users/${ALICE}/devices/${other}`), device({ signPublicKey: 'short' })));
    await assertSucceeds(setDoc(doc(otherSession, `users/${ALICE}/devices/${other}`), device()));
  });
  test('hardware tag: optional, set once, immutable', async () => {
    const owner = db(ALICE);
    const tag = 'A'.repeat(43) + '=';
    const fresh = '33333333-4444-4555-8666-777777777777';
    const freshSession = db(ALICE, true, fresh);
    await assertFails(setDoc(doc(freshSession, `users/${ALICE}/devices/${fresh}`), device({ hwTag: 'short' })));
    await assertSucceeds(setDoc(doc(freshSession, `users/${ALICE}/devices/${fresh}`), device({ hwTag: tag })));
    await assertFails(updateDoc(doc(owner, `users/${ALICE}/devices/${fresh}`), { hwTag: 'B'.repeat(43) + '=' }));
    // Backfill on a device that has none.
    await assertSucceeds(updateDoc(doc(owner, `users/${ALICE}/devices/${DEV}`), { hwTag: tag }));
  });
  test('clients can never hard-delete (anti-wipe; account deletion is server-side)', async () => {
    const owner = db(ALICE);
    await assertFails(deleteDoc(doc(owner, `users/${ALICE}/devices/${DEV}`)));
    await assertFails(deleteDoc(doc(owner, `users/${ALICE}/records/${REC}`)));
    await assertFails(deleteDoc(doc(owner, `users/${ALICE}/meta/keys`)));
    await assertFails(deleteDoc(doc(owner, `users/${ALICE}`)));
  });
});

describe('device-bound sessions', () => {
  const OTHER = '44444444-5555-4666-8777-888888888888';

  test('a session without a device binding can read or write nothing', async () => {
    const unbound = db(ALICE, true, null);
    await assertFails(getDoc(doc(unbound, `users/${ALICE}/records/${REC}`)));
    await assertFails(getDoc(doc(unbound, `users/${ALICE}/meta/keys`)));
    await assertFails(getDoc(doc(unbound, `users/${ALICE}/devices/${DEV}`)));
    await assertFails(setDoc(doc(unbound, `users/${ALICE}/devices/${OTHER}`), device()));
  });

  test('a revoked device loses read access immediately', async () => {
    await setDoc(doc(db(ALICE), `users/${ALICE}/records/${REC}`), record(1));
    await setDoc(doc(db(ALICE), `users/${ALICE}/meta/keys`), keys());
    await setDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/devices/${OTHER}`), device());
    // Another device revokes DEV.
    await assertSucceeds(
      updateDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/devices/${DEV}`), { revoked: true, revokedAt: serverTimestamp() }),
    );
    const revoked = db(ALICE); // still holds a valid token bound to DEV
    await assertFails(getDoc(doc(revoked, `users/${ALICE}/records/${REC}`)));
    await assertFails(getDoc(doc(revoked, `users/${ALICE}/meta/keys`)));
    await assertFails(getDoc(doc(revoked, `users/${ALICE}/devices/${OTHER}`)));
    // ...and cannot un-revoke itself or re-register under another id.
    await assertFails(updateDoc(doc(revoked, `users/${ALICE}/devices/${DEV}`), { revoked: false }));
    const fresh = '55555555-6666-4777-8888-999999999999';
    await assertFails(setDoc(doc(revoked, `users/${ALICE}/devices/${fresh}`), device()));
    // The other device is unaffected.
    await assertSucceeds(getDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/records/${REC}`)));
  });

  test('a session can only register its own device', async () => {
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/devices/${OTHER}`), device()));
    await assertSucceeds(setDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/devices/${OTHER}`), device()));
  });

  test('a new device can read the key material before registering', async () => {
    await setDoc(doc(db(ALICE), `users/${ALICE}/meta/keys`), keys());
    await assertSucceeds(getDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/meta/keys`)));
  });

  test('records must name the writing session\'s device', async () => {
    await setDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/devices/${OTHER}`), device());
    // DEV's session claims to be OTHER: rejected even though OTHER is active.
    await assertFails(setDoc(doc(db(ALICE), `users/${ALICE}/records/${REC}`), record(1, { deviceId: OTHER })));
    await assertSucceeds(setDoc(doc(db(ALICE, true, OTHER), `users/${ALICE}/records/${REC}`), record(1, { deviceId: OTHER })));
  });
});
