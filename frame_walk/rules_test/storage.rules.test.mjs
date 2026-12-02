// Firebase Storage security rules (../storage.rules) for photo files: what
// account deletion needs (listing and deleting the user's own files) and the
// existing uploads, reads, and deletions. Run with: npm run test:emulators
import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { deleteObject, getBytes, listAll, ref, uploadBytes } from 'firebase/storage';
import {
  ALICE,
  BOB,
  JPEG,
  JPEG_TYPE,
  createEnvironment,
  photoPath,
  seedSharedRoute,
  seedUser,
} from './helpers.mjs';

let env;
before(async () => {
  env = await createEnvironment();
});
after(() => env?.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
});

const alice = () => env.authenticatedContext(ALICE).storage();
const anonymous = () => env.unauthenticatedContext().storage();
const folder = (uid) => `users/${uid}/walkedRoutes/done/photos`;

describe('authorized', () => {
  test('User A lists their own walk folder (finds files with no metadata)', async () => {
    await seedUser(env, ALICE);
    const listed = await assertSucceeds(listAll(ref(alice(), folder(ALICE))));
    assert.deepEqual(
      listed.items.map((item) => item.fullPath),
      [photoPath(ALICE, 'done', 'photo1')],
    );
  });

  test('User A deletes their own image', async () => {
    await seedUser(env, ALICE);
    await assertSucceeds(deleteObject(ref(alice(), photoPath(ALICE, 'done', 'photo1'))));
  });
});

describe('unauthorized', () => {
  test("User A cannot delete, list, or read User B's images", async () => {
    await seedUser(env, BOB);
    await assertFails(deleteObject(ref(alice(), photoPath(BOB, 'done', 'photo1'))));
    await assertFails(listAll(ref(alice(), folder(BOB))));
    await assertFails(getBytes(ref(alice(), photoPath(BOB, 'done', 'photo1'))));
  });

  test("User A cannot overwrite User B's image to claim it", async () => {
    await seedUser(env, BOB);
    await assertFails(uploadBytes(ref(alice(), photoPath(BOB, 'done', 'photo1')), JPEG, JPEG_TYPE));
  });

  test('User A cannot delete shared route images', async () => {
    await seedUser(env, ALICE);
    await seedSharedRoute(env);
    await assertFails(deleteObject(ref(alice(), 'routes/red/cover.jpg')));
  });

  test('unauthenticated users cannot delete or list anything', async () => {
    await seedUser(env, ALICE);
    await seedSharedRoute(env);
    await assertFails(deleteObject(ref(anonymous(), photoPath(ALICE, 'done', 'photo1'))));
    await assertFails(listAll(ref(anonymous(), folder(ALICE))));
    await assertFails(deleteObject(ref(anonymous(), 'routes/red/cover.jpg')));
  });
});

describe('existing behaviour is preserved', () => {
  test('owners upload to a completed walk and read their images', async () => {
    await seedUser(env, ALICE);
    await assertSucceeds(uploadBytes(ref(alice(), photoPath(ALICE, 'done', 'photo2')), JPEG, JPEG_TYPE));
    await assertSucceeds(getBytes(ref(alice(), photoPath(ALICE, 'done', 'photo1'))));
  });

  test('uploads to an active walk and non-images are refused', async () => {
    await seedUser(env, ALICE);
    await assertFails(uploadBytes(ref(alice(), photoPath(ALICE, 'active', 'photo2')), JPEG, JPEG_TYPE));
    await assertFails(
      uploadBytes(ref(alice(), photoPath(ALICE, 'done', 'notes')), JPEG, { contentType: 'text/plain' }),
    );
  });
});
