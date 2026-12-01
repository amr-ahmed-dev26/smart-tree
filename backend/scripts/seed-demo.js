// npm run seed-demo
// Demo setup in one step: the 4 irrigation zones of the Sheikh Zayed pilot, one sensor
// on the map, and a device bound to it, so `npm run simulate-device` works right away.
// The demo device key is fixed and public (it is in simulate-device.js): revoke it
// with `npm run revoke-device -- dev-demo` before using real hardware.
import { admin, fail } from './_admin.js';
import { keyHash } from '../src/store.js';

const DEMO_KEY = process.env.DEVICE_KEY ?? 'gs_demo_device_key_001';
const box = (id, name, s, w, n, e) => ({
  id,
  data: {
    name,
    latitude: (s + n) / 2,
    longitude: (w + e) / 2,
    radiusMeters: 250,
    polygon: [{ lat: s, lon: w }, { lat: s, lon: e }, { lat: n, lon: e }, { lat: n, lon: w }],
  },
});
const zones = [
  box('mad_zone_residential', 'North Grove', 30.0205, 30.9758, 30.0238, 30.9802),
  box('mad_zone_central', 'Central Lawn', 30.0205, 30.9802, 30.0238, 30.9842),
  box('mad_zone_service', 'South Garden', 30.0172, 30.9758, 30.0205, 30.9802),
  box('mad_zone_entrance', 'Entrance Avenue', 30.0172, 30.9802, 30.0205, 30.9842),
];

const { db, FieldValue } = admin();
try {
  const batch = db.batch();
  for (const z of zones) batch.set(db.collection('zones').doc(z.id), z.data, { merge: true });
  batch.set(db.collection('sensor_nodes').doc('demo-node-01'), {
    name: 'Demo sensor (North Grove)', lat: 30.0222, lon: 30.9780, simulated: false,
  }, { merge: true });
  batch.set(db.collection('devices').doc(keyHash(DEMO_KEY)), {
    deviceId: 'dev-demo', name: 'Demo device', nodeId: 'demo-node-01', zoneId: 'mad_zone_residential',
    createdAt: FieldValue.serverTimestamp(), lastSeenAt: null, revokedAt: null,
  });
  batch.set(db.collection('settings').doc('irrigation'), {
    flowLitersPerMinute: 20, dailyTargetLiters: 2000,
  }, { merge: true });
  await batch.commit();
  console.log('Demo ready: 4 zones, sensor demo-node-01 in North Grove, device dev-demo.');
  console.log('Next: npm run dev   then   npm run simulate-device');
} catch (error) {
  fail(`seed-demo failed: ${error.message}`);
}
