// npm run create-device -- <nodeId> [zoneId|-] [device name]
// Creates a device for an ESP32 and prints its key ONCE.
//   nodeId  the sensor as added on the map (sensor_nodes/{nodeId})
//   zoneId  the irrigation zone whose valve this device controls ("-" = sensor only)
import { randomBytes, randomUUID } from 'node:crypto';
import { admin, fail } from './_admin.js';
import { keyHash } from '../src/store.js';

const [nodeId, zoneArg = '-', ...nameParts] = process.argv.slice(2);
if (!nodeId) fail('Usage: npm run create-device -- <nodeId> [zoneId|-] [device name]');
const zoneId = zoneArg === '-' ? null : zoneArg;
const name = nameParts.join(' ').trim() || `ESP32 ${nodeId}`;

const { db, FieldValue } = admin();
try {
  const node = await db.collection('sensor_nodes').doc(nodeId).get();
  if (!node.exists) fail(`Sensor ${nodeId} not found. Add it on the map first (Map -> Add sensor), then use its id.`);
  if (zoneId && !(await db.collection('zones').doc(zoneId).get()).exists) fail(`Zone ${zoneId} not found.`);

  const key = `gs_${randomBytes(24).toString('hex')}`;
  const deviceId = `dev-${randomUUID().slice(0, 8)}`;
  await db.collection('devices').doc(keyHash(key)).set({
    deviceId, name, nodeId, zoneId, createdAt: FieldValue.serverTimestamp(), lastSeenAt: null, revokedAt: null,
  });
  console.log(`Device ${deviceId} created for sensor ${nodeId}${zoneId ? `, valve in zone ${zoneId}` : ' (sensor only)'}.`);
  console.log(`DEVICE KEY (shown once, put it in the firmware): ${key}`);
} catch (error) {
  fail(`create-device failed: ${error.message}`);
}
