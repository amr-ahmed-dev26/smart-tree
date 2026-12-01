import test from 'node:test';
import assert from 'node:assert/strict';

const { createScheduler, localParts, insidePolygon } = await import('../src/schedules.js');
const { FakeFirestore, FieldValue, Timestamp } = await import('./fake-firestore.js');

// 2026-11-30 is a Monday. Times are UTC in these tests.
async function setup({ at = '2026-11-30T06:02:00Z', weather = null, busy = false, moisture = null } = {}) {
  let clock = new Date(at);
  const now = () => new Date(clock);
  const db = new FakeFirestore(now);
  const put = (p, d) => db.doc(p).set(d);
  const polygon = [{ lat: 30.0, lon: 30.0 }, { lat: 30.0, lon: 30.01 }, { lat: 30.01, lon: 30.01 }, { lat: 30.01, lon: 30.0 }];
  await put('zones/z1', { name: 'North Grove', latitude: 30.005, longitude: 30.005, radiusMeters: 500, polygon });
  await put('schedules/s1', { zoneId: 'z1', zoneName: 'North Grove', times: ['06:00', '18:00'], days: [1, 3, 5], durationMinutes: 20, enabled: true, smartEt: true });
  await put('schedules/off', { zoneId: 'z1', zoneName: 'North Grove', times: ['06:00'], days: [1], durationMinutes: 5, enabled: false, smartEt: false });
  if (moisture != null) {
    await put('sensor_nodes/n1', { name: 'S', lat: 30.004, lon: 30.004, soilMoisture: moisture, updatedAt: Timestamp.fromDate(now()) });
  }
  const scheduler = createScheduler({
    db, FieldValue, now, timeZone: 'UTC', getWeather: async () => weather, isZoneBusy: () => busy,
  });
  return { db, scheduler, setClock: (iso) => { clock = new Date(iso); } };
}

const events = (db) => [...db._col('irrigation_events').entries()];

test('local time and polygon helpers', () => {
  const p = localParts(new Date('2026-11-30T04:30:00Z'), 'Africa/Cairo');
  assert.equal(p.weekday, 1);
  assert.equal(p.hour, 6);
  assert.equal(p.minute, 30);
  const sq = [{ lat: 0, lon: 0 }, { lat: 0, lon: 1 }, { lat: 1, lon: 1 }, { lat: 1, lon: 0 }];
  assert.equal(insidePolygon(0.5, 0.5, sq), true);
  assert.equal(insidePolygon(1.5, 0.5, sq), false);
});

test('a due schedule creates one order with a fixed id, and never twice', async () => {
  const { db, scheduler } = await setup({ weather: { rainExpected: false, et0Mm: 5 } });
  const r = await scheduler.runOnce();
  assert.equal(r.created, 1);
  const [[id, e]] = events(db);
  assert.equal(id, 'sch_s1_202611300600');
  assert.equal(e.status, 'pending');
  assert.equal(e.source, 'schedule');
  assert.equal(e.durationMinutes, 20, 'ET0 5 mm = factor 1');
  assert.equal((await scheduler.runOnce()).created, 0, 'same slot is not fired again');

  // The app (or another server) running the same slot gets ALREADY_EXISTS, not a second order.
  const other = createScheduler({ db, FieldValue, now: () => new Date('2026-11-30T06:03:00Z'), timeZone: 'UTC', getWeather: async () => null });
  const r2 = await other.runOnce();
  assert.equal(r2.created, 0);
  assert.equal(r2.skipped[0].reason, 'already created');
  assert.equal(events(db).length, 1);
});

test('outside the 5-minute window, on another day, or disabled: nothing', async () => {
  for (const at of ['2026-11-30T05:59:00Z', '2026-11-30T06:05:00Z', '2026-12-01T06:01:00Z']) {
    const { db, scheduler } = await setup({ at });
    assert.equal((await scheduler.runOnce()).created, 0, at);
    assert.equal(events(db).length, 0);
  }
});

test('smart schedules: skipped on rain, on wet soil, or when the zone is busy; scaled by ET', async () => {
  let s = await setup({ weather: { rainExpected: true, et0Mm: 4 } });
  let r = await s.scheduler.runOnce();
  assert.equal(r.created, 0);
  assert.equal(r.skipped[0].reason, 'rain expected');

  s = await setup({ weather: { rainExpected: false, et0Mm: 4 }, moisture: 52 });
  r = await s.scheduler.runOnce();
  assert.equal(r.skipped[0].reason, 'soil already wet (52%)');

  s = await setup({ busy: true });
  r = await s.scheduler.runOnce();
  assert.equal(r.skipped[0].reason, 'already irrigating');

  s = await setup({ weather: { rainExpected: false, et0Mm: 7 }, moisture: 20 });
  await s.scheduler.runOnce();
  assert.equal(events(s.db)[0][1].durationMinutes, 28, '20 min x (7/5)');

  s = await setup({ weather: null }); // weather down: November average 3.2 mm
  await s.scheduler.runOnce();
  assert.equal(events(s.db)[0][1].durationMinutes, 13, '20 x 0.64 = 12.8');
});
