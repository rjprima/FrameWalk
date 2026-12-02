// Shared setup for the rules tests. Everything here talks to the local
// Firebase emulators under the demo-framewalk project ID. demo- projects can't
// reach real Firebase, so these tests can never touch production data.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc, Timestamp } from 'firebase/firestore';
import { ref, uploadBytes } from 'firebase/storage';

const projectRoot = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');

export const PROJECT_ID = 'demo-framewalk';
export const ALICE = 'alice-uid';
export const BOB = 'bob-uid';

// Bytes that start like a JPEG.
export const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);
export const JPEG_TYPE = { contentType: 'image/jpeg' };

function emulator(variable) {
  const value = process.env[variable];
  if (!value) {
    throw new Error(`${variable} is not set. Run the tests with: npm run test:emulators`);
  }
  const [host, port] = value.split(':');
  return { host, port: Number(port) };
}

export function createEnvironment() {
  return initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync(path.join(projectRoot, 'firestore.rules'), 'utf8'),
      ...emulator('FIRESTORE_EMULATOR_HOST'),
    },
    storage: {
      rules: fs.readFileSync(path.join(projectRoot, 'storage.rules'), 'utf8'),
      ...emulator('FIREBASE_STORAGE_EMULATOR_HOST'),
    },
  });
}

export const usernameOf = (uid) => uid.replace('-uid', '');
export const photoPath = (uid, walkId, photoId) =>
  `users/${uid}/walkedRoutes/${walkId}/photos/${photoId}`;

// One user's data as FrameWalk writes it: the account and its username
// reservation, a completed walk with a GPS point and a photo (metadata and
// file), and an active walk. [marked] adds the account deletion marker.
export async function seedUser(env, uid, { marked = false } = {}) {
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const username = usernameOf(uid);
    await setDoc(doc(db, `usernames/${username}`), { uid });
    await setDoc(doc(db, `users/${uid}`), {
      username,
      email: `${username}@example.com`,
      routesCompleted: 1,
      photosTaken: 1,
      createdAt: Timestamp.now(),
      ...(marked ? { deletionRequestedAt: Timestamp.now() } : {}),
    });
    const walk = {
      userId: uid,
      routeId: 'red',
      routeTitle: 'Red Square Walk',
      status: 'completed',
      startedAt: Timestamp.fromMillis(Date.now() - 3600_000),
      completedAt: Timestamp.now(),
      stopIds: ['red_1'],
      promptIds: [],
      reachedStopIds: ['red_1'],
      stops: [],
      distanceMeters: 100,
      locationPointCount: 1,
    };
    await setDoc(doc(db, `users/${uid}/walks/done`), walk);
    const { completedAt, ...active } = walk;
    await setDoc(doc(db, `users/${uid}/walks/active`), { ...active, status: 'active' });
    await setDoc(doc(db, `users/${uid}/walks/done/locationPoints/p000000`), {
      sequence: 0,
      latitude: 47.65,
      longitude: -122.3,
      recordedAt: Timestamp.now(),
    });
    await setDoc(doc(db, `users/${uid}/walks/done/photos/photo1`), {
      photoId: 'photo1',
      userId: uid,
      walkedRouteId: 'done',
      storagePath: photoPath(uid, 'done', 'photo1'),
      stopId: 'red_1',
      uploadedAt: Timestamp.now(),
      contentType: 'image/jpeg',
      sizeBytes: JPEG.length,
    });
    await uploadBytes(ref(context.storage(), photoPath(uid, 'done', 'photo1')), JPEG, JPEG_TYPE);
  });
}

// A shared route definition. FrameWalk's routes ship with the app today; this
// stands in for routes kept in Firestore or Storage, which no account
// deletion may touch.
export async function seedSharedRoute(env) {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'routes/red'), { name: 'Red Square Walk' });
    await setDoc(doc(context.firestore(), 'routes/red/stops/red_1'), { name: 'Red Square' });
    await uploadBytes(ref(context.storage(), 'routes/red/cover.jpg'), JPEG, JPEG_TYPE);
  });
}
