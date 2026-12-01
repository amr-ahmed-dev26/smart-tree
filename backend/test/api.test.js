import test from 'node:test';
import assert from 'node:assert/strict';

process.env.LOG_LEVEL = 'silent';

const { createApp } = await import('../src/app.js');
const { createStore, keyHash } = await import('../src/store.js');
const { FakeFirestore, FieldValue, Timestamp } = await import('./fake-firestore.js');

const config = {
  pendingExpirySec: 120, ackTimeoutSec: 60, executionGraceSec: 30,
  nodeWriteSec: 30, readingLogMin: 10, heartbeatSec: 60, deviceCacheSec: 60, defaultFlowLitersPerMinute: 20,
};
const KEY_A = 'gs_test_device_key_aaaa';
const KEY_B = 'gs_test_device_key_bbbb';
const KEY_SENSOR = 'gs_test_sensor_only_ccc';
const KEY_REVOKED = 'gs_test_revoked_key_ddd';

async function setup() {
  let clock = new Date('2026-11-29T10:00:00Z');
  const now = () => new Date(clock);
  const db = new FakeFirestore(now);
  const put = (path, data) => db.doc(path).set(data);
  await put('sensor_nodes/node-1', { name: 'Sensor 1', lat: 30.02, lon: 30.98, simulated: false });
  await put('sensor_nodes/node-2', { name: 'Sensor 2', lat: 30.021, lon: 30.981, simulated: false });
  await put('zones/zone-a', { name: 'Zone A', latitude: 30.02, longitude: 30.98, radiusMeters: 100 });
  await put('settings/irrigation', { flowLitersPerMinute: 25, dailyTargetLiters: 2000 });
  await put(`devices/${keyHash(KEY_A)}`, { deviceId: 'dev-a', name: 'A', nodeId: 'node-1', zoneId: 'zone-a', revokedAt: null });
  await put(`devices/${keyHash(KEY_B)}`, { deviceId: 'dev-b', name: 'B', nodeId: 'node-2', zoneId: 'zone-a', revokedAt: null });
  await put(`devices/${keyHash(KEY_SENSOR)}`, { deviceId: 'dev-s', name: 'S', nodeId: 'node-2', zoneId: null, revokedAt: null });
  await put(`devices/${keyHash(KEY_REVOKED)}`, { deviceId: 'dev-r', name: 'R', nodeId: 'node-1', zoneId: 'zone-a', revokedAt: Timestamp.fromDate(now()) });
  await put(`devices/${keyHash('gs_unregistered_node_key')}`, { deviceId: 'dev-u', name: 'U', nodeId: 'node-404', zoneId: null, revokedAt: null });

  const store = createStore({ db, FieldValue, Timestamp, config, now });
  store.startListening();
  const app = createApp({ store, allowedOrigins: [] });
  const server = await new Promise((resolve) => { const s = app.listen(0, () => resolve(s)); });
  const base = `http://127.0.0.1:${server.address().port}`;

  const call = async (method, path, { key, body } = {}) => {
    const res = await fetch(`${base}${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', ...(key ? { 'X-Device-Key': key } : {}) },
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    });
    return { status: res.status, json: await res.json().catch(() => null) };
  };
  // What the Flutter app writes when someone presses "Irrigate" (IrrigationHub.requestIrrigation)
  const requestIrrigation = async (id, minutes = 15, extra = {}) => put(`irrigation_events/${id}`, {
    zoneId: 'zone-a', zoneName: 'Zone A', durationMinutes: minutes, status: 'pending',
    requestedAt: Timestamp.fromDate(now()), requestedBy: 'uid-manager', source: 'manual', simulated: false, ...extra,
  });
  const tick = (seconds) => { clock = new Date(clock.getTime() + seconds * 1000); };
  const close = () => new Promise((resolve) => { store.stopListening(); server.close(resolve); });
  return { db, store, call, requestIrrigation, tick, close, now };
}

test('health and device authentication', async () => {
  const t = await setup();
  try {
    assert.deepEqual((await t.call('GET', '/api/health')).json, { status: 'ok', firestore: 'up' });
    assert.equal((await t.call('GET', '/api/device/commands/next')).status, 401);
    assert.equal((await t.call('GET', '/api/device/commands/next', { key: 'gs_not_a_real_key_000' })).status, 401);
    assert.equal((await t.call('GET', '/api/device/commands/next', { key: KEY_REVOKED })).status, 401);
    assert.equal((await t.call('GET', '/api/nope')).status, 404);
    // Heartbeat: written once, then at most once a minute
    await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    const first = t.db.data(`devices/${keyHash(KEY_A)}`).lastSeenAt.toMillis();
    t.tick(20);
    await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    assert.equal(t.db.data(`devices/${keyHash(KEY_A)}`).lastSeenAt.toMillis(), first);
    t.tick(61);
    await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    assert.ok(t.db.data(`devices/${keyHash(KEY_A)}`).lastSeenAt.toMillis() > first);
  } finally { await t.close(); }
});

test('readings update the live node value and the history, within the free-plan write limits', async () => {
  const t = await setup();
  try {
    assert.equal((await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 140 } })).status, 400);
    assert.equal((await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 20, extra: 1 } })).status, 400);
    assert.equal((await t.call('POST', '/api/device/readings', { key: KEY_A, body: '{bad json' })).status, 400);
    const missing = await t.call('POST', '/api/device/readings', { key: 'gs_unregistered_node_key', body: { moisture: 30 } });
    assert.equal(missing.status, 409);
    assert.equal(missing.json.error.code, 'NODE_NOT_REGISTERED');

    const r1 = await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 31.5, temperature: 27 } });
    assert.equal(r1.status, 201);
    assert.deepEqual(r1.json.data, { nodeId: 'node-1', nodeUpdated: true, logged: true });
    const node = t.db.data('sensor_nodes/node-1');
    assert.equal(node.soilMoisture, 31.5);
    assert.equal(node.temperature, 27);
    assert.equal(node.name, 'Sensor 1', 'map data kept');
    assert.equal(node.lat, 30.02);

    // The ESP32 sends every 10 s: 6 readings a minute → 2 node writes, no extra history
    for (let i = 0; i < 6; i++) {
      t.tick(10);
      await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 31 - i } });
    }
    const readings = [...t.db._col('sensor_readings').values()];
    assert.equal(readings.length, 1);
    // written at +30 s (29%) and +60 s (26%), skipped in between
    assert.equal(t.db.data('sensor_nodes/node-1').soilMoisture, 26);
    t.tick(600);
    const r3 = await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 22 } });
    assert.deepEqual(r3.json.data, { nodeId: 'node-1', nodeUpdated: true, logged: true });
    const history = [...t.db._col('sensor_readings').values()];
    assert.equal(history.length, 2);
    assert.deepEqual(Object.keys(history[1]).sort(),
      ['at', 'ec', 'humidity', 'nitrogen', 'nodeId', 'ph', 'phosphorus', 'potassium', 'simulated', 'soilMoisture', 'temperature']);
    assert.equal(history[1].simulated, false);
    assert.equal(history[1].ph, null, 'old firmware (moisture only) stores null, not a stale value');
  } finally { await t.close(); }
});

test('7-in-1 readings: EC, pH and NPK are stored, impossible values are refused', async () => {
  const t = await setup();
  try {
    const bad = [{ ph: 15 }, { ec: -1 }, { nitrogen: 5000 }, { ph: '7' }];
    for (const extra of bad) {
      const r = await t.call('POST', '/api/device/readings', { key: KEY_A, body: { moisture: 30, ...extra } });
      assert.equal(r.status, 400, JSON.stringify(extra));
    }
    const body = { moisture: 28.4, temperature: 24.1, ec: 812, ph: 7.35, nitrogen: 41, phosphorus: 18, potassium: 120 };
    const ok = await t.call('POST', '/api/device/readings', { key: KEY_A, body });
    assert.equal(ok.status, 201);
    const node = t.db.data('sensor_nodes/node-1');
    assert.equal(node.ec, 812);
    assert.equal(node.ph, 7.35);
    assert.equal(node.nitrogen, 41);
    assert.equal(node.phosphorus, 18);
    assert.equal(node.potassium, 120);
    const [log] = [...t.db._col('sensor_readings').values()];
    assert.equal(log.potassium, 120);
  } finally { await t.close(); }
});

test('a command requested in the app reaches the zone valve and completes', async () => {
  const t = await setup();
  try {
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_SENSOR })).json, { data: null });
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json, { data: null });

    await t.requestIrrigation('cmd-1', 12);
    const next = await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    assert.deepEqual(next.json.data, { id: 1, durationMinutes: 12, status: 'Sent' });
    // Polling again before the ack returns the same command
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json.data, next.json.data);
    // The other valve in the zone does not get it
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_B })).json, { data: null });
    assert.equal(t.db.data('irrigation_events/cmd-1').status, 'pending');
    assert.equal(t.db.data('irrigation_events/cmd-1').deviceId, 'dev-a');

    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_B, body: { status: 'Executing' } })).status, 404);
    assert.equal((await t.call('POST', '/api/device/commands/abc/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 400);
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Running' } })).status, 400);

    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 200);
    assert.equal(t.db.data('irrigation_events/cmd-1').status, 'running');
    assert.ok(t.db.data('irrigation_events/cmd-1').startedAt);
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 200);
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json, { data: null });

    t.tick(12 * 60);
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Completed' } })).status, 200);
    const done = t.db.data('irrigation_events/cmd-1');
    assert.equal(done.status, 'done');
    assert.equal(done.litersUsed, 12 * 25);
    assert.ok(done.finishedAt.toMillis() > done.startedAt.toMillis());
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 409);

    // Next command gets the next small number (the ESP32 stores ids as 32-bit)
    await t.requestIrrigation('1764410000000', 5);
    assert.equal((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json.data.id, 2);
    const failed = await t.call('POST', '/api/device/commands/2/ack', { key: KEY_A, body: { status: 'Failed', message: 'Low water pressure' } });
    assert.equal(failed.status, 200);
    assert.equal(t.db.data('irrigation_events/1764410000000').status, 'failed');
    assert.equal(t.db.data('irrigation_events/1764410000000').resultMessage, 'Low water pressure');
  } finally { await t.close(); }
});

test('stop from the app: a running valve learns it was cancelled on its next check', async () => {
  const t = await setup();
  try {
    await t.requestIrrigation('cmd-stop', 20);
    await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 200);
    // The firmware repeats "Executing" every few seconds while the valve is open: still fine.
    assert.equal((await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } })).status, 200);
    // "Stop all valves" in the app
    await t.db.doc('irrigation_events/cmd-stop').update({ status: 'cancelled', finishedAt: Timestamp.fromDate(new Date()) });
    const check = await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Executing' } });
    assert.equal(check.status, 409, 'firmware closes the valve on 409');
    assert.equal(t.db.data('irrigation_events/cmd-stop').status, 'cancelled');
  } finally { await t.close(); }
});

test('oldest command first; simulated and cancelled commands are left to the app', async () => {
  const t = await setup();
  try {
    await t.requestIrrigation('sim', 5, { simulated: true });
    t.tick(1);
    await t.requestIrrigation('older', 5);
    t.tick(1);
    await t.requestIrrigation('newer', 7);
    assert.equal((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json.data.durationMinutes, 5);
    assert.equal(t.db.data('irrigation_events/older').deviceCommandNo, 1);
    assert.equal(t.db.data('irrigation_events/sim').deviceCommandNo, undefined);
    // The other valve in the zone takes the next one
    assert.equal((await t.call('GET', '/api/device/commands/next', { key: KEY_B })).json.data.durationMinutes, 7);
    // Cancelled in the app before delivery → never sent
    await t.requestIrrigation('cancel-me', 3);
    await t.db.doc('irrigation_events/cancel-me').update({ status: 'cancelled' });
    await t.call('POST', '/api/device/commands/1/ack', { key: KEY_A, body: { status: 'Completed' } });
    assert.deepEqual((await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json, { data: null });
  } finally { await t.close(); }
});

test('safety net: unpicked, unacknowledged and overrunning commands fail', async () => {
  const t = await setup();
  try {
    await t.requestIrrigation('never-picked', 10);
    await t.requestIrrigation('sim-running', 10, { simulated: true, status: 'running', startedAt: Timestamp.fromDate(t.now()) });
    t.tick(60);
    assert.deepEqual(await t.store.sweepOnce(), { expired: 0, unacked: 0, overrun: 0 });
    t.tick(61);
    assert.deepEqual(await t.store.sweepOnce(), { expired: 1, unacked: 0, overrun: 0 });
    assert.equal(t.db.data('irrigation_events/never-picked').status, 'failed');
    assert.equal(t.db.data('irrigation_events/never-picked').resultMessage, 'NOT_PICKED_UP');

    await t.requestIrrigation('no-ack', 10);
    await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    t.tick(61);
    assert.deepEqual(await t.store.sweepOnce(), { expired: 0, unacked: 1, overrun: 0 });
    assert.equal(t.db.data('irrigation_events/no-ack').resultMessage, 'NO_ACK');

    await t.requestIrrigation('overrun', 1);
    const { id } = (await t.call('GET', '/api/device/commands/next', { key: KEY_A })).json.data;
    await t.call('POST', `/api/device/commands/${id}/ack`, { key: KEY_A, body: { status: 'Executing' } });
    t.tick(80);
    assert.deepEqual(await t.store.sweepOnce(), { expired: 0, unacked: 0, overrun: 0 });
    t.tick(20);
    assert.deepEqual(await t.store.sweepOnce(), { expired: 0, unacked: 0, overrun: 1 });
    assert.equal(t.db.data('irrigation_events/overrun').resultMessage, 'DEVICE_TIMEOUT');
    // The simulator's command is never touched
    assert.equal(t.db.data('irrigation_events/sim-running').status, 'running');
  } finally { await t.close(); }
});

test('a device polling every 3 s costs no Firestore reads', async () => {
  const t = await setup();
  try {
    await t.call('GET', '/api/device/commands/next', { key: KEY_A }); // first call loads the device
    const before = t.db.reads;
    for (let i = 0; i < 15; i++) {
      t.tick(3);
      await t.call('GET', '/api/device/commands/next', { key: KEY_A });
    }
    assert.equal(t.db.reads - before, 0);
  } finally { await t.close(); }
});
