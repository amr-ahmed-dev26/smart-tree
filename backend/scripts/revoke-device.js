// npm run revoke-device -- <deviceId>
// Stops a device key from working (for a lost board or a leaked key).
import { admin, fail } from './_admin.js';

const [deviceId] = process.argv.slice(2);
if (!deviceId) fail('Usage: npm run revoke-device -- <deviceId>');

const { db, FieldValue } = admin();
const found = await db.collection('devices').where('deviceId', '==', deviceId).get();
if (found.empty) fail(`Device ${deviceId} not found.`);
for (const doc of found.docs) await doc.ref.update({ revokedAt: FieldValue.serverTimestamp() });
console.log(`Device ${deviceId} revoked. The server forgets cached keys within a minute.`);
