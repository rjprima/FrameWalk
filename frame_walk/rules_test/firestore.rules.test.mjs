// Firestore security rules (../firestore.rules) for account deletion, and the
// existing account, walk, and photo operations that must keep working.
// Run with: npm run test:emulators
import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  increment,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import { ALICE, BOB, createEnvironment, photoPath, seedSharedRoute, seedUser } from './helpers.mjs';

let env;
before(async () => {
  env = await createEnvironment();
});
after(() => env?.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
});

const alice = () => env.authenticatedContext(ALICE, { email: 'alice@example.com' }).firestore();
const anonymous = () => env.unauthenticatedContext().firestore();
const mark = (db, uid) =>
  updateDoc(doc(db, `users/${uid}`), { deletionRequestedAt: serverTimestamp() });
const releaseAccount = (db, uid, username) =>
  writeBatch(db)
    .delete(doc(db, `usernames/${username}`))
    .delete(doc(db, `users/${uid}`))
    .commit();

async function existsAdmin(path) {
  let found;
  await env.withSecurityRulesDisabled(async (context) => {
    found = (await getDoc(doc(context.firestore(), path))).exists();
  });
  return found;
}

describe('authorized: the full client-side account deletion', () => {
  test("User A deletes all of their own data in AuthService's order", async () => {
    await seedUser(env, ALICE);
    const db = alice();
    await assertSucceeds(mark(db, ALICE));
    await assertSucceeds(deleteDoc(doc(db, `users/${ALICE}/walks/done/photos/photo1`)));
    await assertSucceeds(deleteDoc(doc(db, `users/${ALICE}/walks/done/locationPoints/p000000`)));
    await assertSucceeds(deleteDoc(doc(db, `users/${ALICE}/walks/done`)));
    await assertSucceeds(deleteDoc(doc(db, `users/${ALICE}/walks/active`)));
    await assertSucceeds(releaseAccount(db, ALICE, 'alice'));

    for (const path of [`users/${ALICE}`, 'usernames/alice', `users/${ALICE}/walks/done`]) {
      assert.equal(await existsAdmin(path), false, path);
    }
  });

  test('a released username can be claimed by a new account', async () => {
    await seedUser(env, ALICE, { marked: true });
    await assertSucceeds(releaseAccount(alice(), ALICE, 'alice'));

    const carol = env.authenticatedContext('carol-uid', { email: 'carol@example.com' }).firestore();
    await assertSucceeds(
      writeBatch(carol)
        .set(doc(carol, 'usernames/alice'), { uid: 'carol-uid' })
        .set(doc(carol, 'users/carol-uid'), {
          username: 'Alice',
          email: 'carol@example.com',
          routesCompleted: 0,
          photosTaken: 0,
          createdAt: serverTimestamp(),
        })
        .commit(),
    );
  });

  test('a walk left after the account document is gone can be removed (retry)', async () => {
    await seedUser(env, ALICE, { marked: true });
    await env.withSecurityRulesDisabled((c) => deleteDoc(doc(c.firestore(), `users/${ALICE}`)));
    await assertSucceeds(deleteDoc(doc(alice(), `users/${ALICE}/walks/done`)));
  });

  test('a leftover reservation can be released once the account is gone (retry)', async () => {
    await seedUser(env, ALICE, { marked: true });
    await env.withSecurityRulesDisabled((c) => deleteDoc(doc(c.firestore(), `users/${ALICE}`)));
    await assertSucceeds(deleteDoc(doc(alice(), 'usernames/alice')));
  });
});

describe('the deletion marker', () => {
  test('must be the server time', async () => {
    await seedUser(env, ALICE);
    await assertFails(
      updateDoc(doc(alice(), `users/${ALICE}`), { deletionRequestedAt: Timestamp.fromMillis(0) }),
    );
  });

  test('cannot be combined with other changes', async () => {
    await seedUser(env, ALICE);
    await assertFails(
      updateDoc(doc(alice(), `users/${ALICE}`), {
        deletionRequestedAt: serverTimestamp(),
        username: 'renamed',
      }),
    );
  });

  test('cannot be changed or removed once set', async () => {
    await seedUser(env, ALICE, { marked: true });
    await assertFails(mark(alice(), ALICE));
    await assertFails(
      updateDoc(doc(alice(), `users/${ALICE}`), { deletionRequestedAt: deleteField() }),
    );
  });

  test("User A cannot mark User B's account", async () => {
    await seedUser(env, BOB);
    await assertFails(mark(alice(), BOB));
  });
});

describe('unauthorized: before marking, or against User B', () => {
  test('User A cannot delete their own completed walk without marking', async () => {
    await seedUser(env, ALICE);
    await assertFails(deleteDoc(doc(alice(), `users/${ALICE}/walks/done`)));
  });

  test('User A cannot delete their own account document without marking', async () => {
    await seedUser(env, ALICE);
    await assertFails(releaseAccount(alice(), ALICE, 'alice'));
  });

  test('User A cannot delete the account but keep the username', async () => {
    await seedUser(env, ALICE, { marked: true });
    await assertFails(deleteDoc(doc(alice(), `users/${ALICE}`)));
  });

  test('User A cannot release the username but keep the account', async () => {
    await seedUser(env, ALICE, { marked: true });
    await assertFails(deleteDoc(doc(alice(), 'usernames/alice')));
  });

  test("User A cannot delete User B's account document, even if B is marked", async () => {
    await seedUser(env, BOB, { marked: true });
    await assertFails(deleteDoc(doc(alice(), `users/${BOB}`)));
    await assertFails(releaseAccount(alice(), BOB, 'bob'));
  });

  test("User A cannot release User B's username, even bundled with their own deletion", async () => {
    await seedUser(env, ALICE, { marked: true });
    await seedUser(env, BOB);
    const db = alice();
    await assertFails(deleteDoc(doc(db, 'usernames/bob')));
    await assertFails(
      writeBatch(db)
        .delete(doc(db, 'usernames/bob'))
        .delete(doc(db, 'usernames/alice'))
        .delete(doc(db, `users/${ALICE}`))
        .commit(),
    );
  });

  test("User A cannot delete User B's walked routes, even if B is marked", async () => {
    await seedUser(env, BOB, { marked: true });
    await assertFails(deleteDoc(doc(alice(), `users/${BOB}/walks/done`)));
    await assertFails(deleteDoc(doc(alice(), `users/${BOB}/walks/active`)));
  });

  test("User A cannot delete User B's nested walk data", async () => {
    await seedUser(env, BOB, { marked: true });
    await assertFails(deleteDoc(doc(alice(), `users/${BOB}/walks/done/locationPoints/p000000`)));
  });

  test("User A cannot delete User B's photo metadata", async () => {
    await seedUser(env, BOB);
    await assertFails(deleteDoc(doc(alice(), `users/${BOB}/walks/done/photos/photo1`)));
  });

  test('User A cannot delete shared route definitions', async () => {
    await seedUser(env, ALICE, { marked: true });
    await seedSharedRoute(env);
    await assertFails(deleteDoc(doc(alice(), 'routes/red')));
    await assertFails(deleteDoc(doc(alice(), 'routes/red/stops/red_1')));
  });
});

describe('spoofing and changing ownership', () => {
  test("User A cannot take over User B's reservation to release it", async () => {
    await seedUser(env, BOB);
    await assertFails(setDoc(doc(alice(), 'usernames/bob'), { uid: ALICE }));
    await assertFails(updateDoc(doc(alice(), 'usernames/bob'), { uid: ALICE }));
  });

  test('User A cannot re-point their photo at User B', async () => {
    await seedUser(env, ALICE);
    const photo = doc(alice(), `users/${ALICE}/walks/done/photos/photo1`);
    await assertFails(updateDoc(photo, { userId: BOB }));
    await assertFails(updateDoc(photo, { storagePath: photoPath(BOB, 'done', 'photo1') }));
  });

  test('User A cannot reopen a completed walk to delete it as active', async () => {
    await seedUser(env, ALICE);
    await assertFails(updateDoc(doc(alice(), `users/${ALICE}/walks/done`), { status: 'active' }));
  });

  test('User A cannot write a walk claiming User B as its owner', async () => {
    await seedUser(env, ALICE);
    await assertFails(updateDoc(doc(alice(), `users/${ALICE}/walks/active`), { userId: BOB }));
  });
});

describe('unauthenticated users', () => {
  test('every protected deletion is denied', async () => {
    await seedUser(env, ALICE, { marked: true });
    await seedSharedRoute(env);
    const db = anonymous();
    for (const path of [
      `users/${ALICE}`,
      'usernames/alice',
      `users/${ALICE}/walks/done`,
      `users/${ALICE}/walks/active`,
      `users/${ALICE}/walks/done/locationPoints/p000000`,
      `users/${ALICE}/walks/done/photos/photo1`,
      'routes/red',
    ]) {
      await assertFails(deleteDoc(doc(db, path)));
    }
    await assertFails(mark(db, ALICE));
  });
});

describe('existing behaviour is preserved', () => {
  test('account creation with a username reservation; a taken name is refused', async () => {
    await seedUser(env, BOB);
    const db = alice();
    const create = (username) =>
      writeBatch(db)
        .set(doc(db, `usernames/${username}`), { uid: ALICE })
        .set(doc(db, `users/${ALICE}`), {
          username,
          email: 'alice@example.com',
          routesCompleted: 0,
          photosTaken: 0,
          createdAt: serverTimestamp(),
        })
        .commit();
    await assertFails(create('bob'));
    await assertSucceeds(create('alice'));
  });

  test('email sync and counter updates; other fields stay locked', async () => {
    await seedUser(env, ALICE);
    const account = doc(alice(), `users/${ALICE}`);
    await assertSucceeds(updateDoc(account, { email: 'alice@example.com' }));
    await assertSucceeds(updateDoc(account, { routesCompleted: increment(1) }));
    await assertSucceeds(updateDoc(account, { photosTaken: increment(-1) }));
    await assertFails(updateDoc(account, { username: 'renamed' }));
    await assertFails(updateDoc(account, { email: 'someone@example.com' }));
  });

  test('a marked account still takes the normal counter updates', async () => {
    await seedUser(env, ALICE, { marked: true });
    await assertSucceeds(
      updateDoc(doc(alice(), `users/${ALICE}`), { photosTaken: increment(1) }),
    );
  });

  test('owners read their data; others cannot', async () => {
    await seedUser(env, ALICE);
    await seedUser(env, BOB);
    const db = alice();
    await assertSucceeds(getDoc(doc(db, `users/${ALICE}`)));
    await assertSucceeds(getDoc(doc(db, `users/${ALICE}/walks/done/photos/photo1`)));
    await assertSucceeds(getDoc(doc(db, 'usernames/bob')));
    await assertFails(getDoc(doc(db, `users/${BOB}`)));
    await assertFails(getDoc(doc(db, `users/${BOB}/walks/done`)));
  });

  test('starting, recording, completing, and cancelling walks', async () => {
    await seedUser(env, ALICE);
    const db = alice();
    const walk = doc(db, `users/${ALICE}/walks/new`);
    await assertSucceeds(
      setDoc(walk, {
        userId: ALICE,
        routeId: 'red',
        routeTitle: 'Red Square Walk',
        status: 'active',
        startedAt: Timestamp.fromMillis(Date.now() - 60_000),
        stopIds: ['red_1'],
      }),
    );
    await assertSucceeds(
      setDoc(doc(db, `users/${ALICE}/walks/new/locationPoints/p000000`), {
        sequence: 0,
        latitude: 47.65,
        longitude: -122.3,
        recordedAt: Timestamp.now(),
      }),
    );
    await assertSucceeds(
      writeBatch(db)
        .update(walk, { status: 'completed', completedAt: Timestamp.now() })
        .update(doc(db, `users/${ALICE}`), { routesCompleted: increment(1) })
        .commit(),
    );
    await assertSucceeds(deleteDoc(doc(db, `users/${ALICE}/walks/active`)));
  });

  test('saving, re-associating, and deleting photo metadata', async () => {
    await seedUser(env, ALICE);
    const db = alice();
    const photo = doc(db, `users/${ALICE}/walks/done/photos/photo2`);
    await assertSucceeds(
      setDoc(photo, {
        photoId: 'photo2',
        userId: ALICE,
        walkedRouteId: 'done',
        storagePath: photoPath(ALICE, 'done', 'photo2'),
        stopId: null,
        uploadedAt: Timestamp.now(),
        contentType: 'image/jpeg',
        sizeBytes: 10,
      }),
    );
    await assertSucceeds(updateDoc(photo, { stopId: 'red_1', updatedAt: Timestamp.now() }));
    // Existing photo deletion: metadata and count together, unmarked account.
    await assertSucceeds(
      writeBatch(db)
        .delete(photo)
        .update(doc(db, `users/${ALICE}`), { photosTaken: increment(-1) })
        .commit(),
    );
  });
});
