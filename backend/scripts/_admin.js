import 'dotenv/config';
import { initFirebase } from '../src/firebase.js';

// Scripts use the same Firebase Admin credentials as the server (.env),
// or the emulator when FIRESTORE_EMULATOR_HOST is set.
export function admin() {
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!projectId) throw new Error('Missing FIREBASE_PROJECT_ID in .env');
  if (process.env.FIRESTORE_EMULATOR_HOST) return initFirebase({ projectId, emulator: true });
  for (const name of ['FIREBASE_CLIENT_EMAIL', 'FIREBASE_PRIVATE_KEY']) {
    if (!process.env[name]) throw new Error(`Missing ${name} in .env (Firebase Console -> Project settings -> Service accounts)`);
  }
  return initFirebase({
    projectId,
    clientEmail: process.env.FIREBASE_CLIENT_EMAIL,
    privateKey: process.env.FIREBASE_PRIVATE_KEY.replace(/\\n/g, '\n'),
  });
}

export function fail(message) {
  console.error(message);
  process.exit(1);
}
