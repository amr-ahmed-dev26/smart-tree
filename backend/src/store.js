import { createHash } from 'node:crypto';
import { ApiError } from './errors.js';

// Everything the server reads and writes in Firestore, in one place.
//
// Collections (shared by the whole company, same shapes the Flutter app uses):
//   devices/{sha256(key)}   {deviceId, name, nodeId, zoneId|null, createdAt, lastSeenAt, revokedAt}
//   sensor_nodes/{nodeId}   {name, lat, lon, soilMoisture, temperature, humidity, updatedAt, simulated}
//   sensor_readings/{auto}  {nodeId, soilMoisture, temperature, humidity, at, simulated}
//   irrigation_events/{id}  {zoneId, zoneName, durationMinutes, status, requestedAt, startedAt, finishedAt,
//                            litersUsed, source, simulated, requestedBy,
//                            + set here: deviceId, deviceCommandNo, deliveredAt, resultMessage}
//   settings/irrigation     {flowLitersPerMinute, dailyTargetLiters}
//   counters/device_commands {next}   small numbers for the ESP32 (it stores command ids as 32-bit long)
//
// App statuses: pending → running → done | failed | cancelled.
// The ESP32 speaks the old contract (Sent / Executing / Completed / Failed); it is translated here.

export const keyHash = (key) => createHash('sha256').update(key).digest('hex');

export function createStore({ db, FieldValue, Timestamp, config, now = () => new Date() }) {
  const col = (name) => db.collection(name);
  const ts = (date) => Timestamp.fromDate(date);
  const ms = (v) => (v == null ? null : typeof v.toMillis === 'function' ? v.toMillis() : new Date(v).getTime());

  const deviceCache = new Map(); // hash -> { at, device }
  const lastHeartbeat = new Map(); // hash -> ms
  const lastNodeWrite = new Map(); // nodeId -> ms
  const lastReadingLog = new Map(); // nodeId -> ms

  // Open irrigation commands (pending + running), kept up to date by a Firestore listener,
  // so a device polling every 3 s costs no reads at all.
  let openEvents = new Map();
  let unsubscribe = null;
  let listenerError = null;

  function startListening() {
    if (unsubscribe) return;
    unsubscribe = col('irrigation_events')
      .where('status', 'in', ['pending', 'running'])
      .onSnapshot(
        (snap) => {
          openEvents = new Map(snap.docs.map((d) => [d.id, d.data()]));
          listenerError = null;
        },
        (error) => { listenerError = error; },
      );
  }

  function stopListening() {
    if (unsubscribe) unsubscribe();
    unsubscribe = null;
  }

  // ───────── devices ─────────
  async function findDevice(key) {
    const hash = keyHash(key);
    const hit = deviceCache.get(hash);
    if (hit && now() - hit.at < config.deviceCacheSec * 1000) return hit.device;
    const snap = await col('devices').doc(hash).get();
    const data = snap.exists ? snap.data() : null;
    const device = data && !data.revokedAt
      ? Object.freeze({ hash, deviceId: data.deviceId, name: data.name, nodeId: data.nodeId, zoneId: data.zoneId ?? null })
      : null;
    deviceCache.set(hash, { at: now(), device });
    return device;
  }

  async function heartbeat(device) {
    const t = now().getTime();
    const last = lastHeartbeat.get(device.hash) ?? 0;
    if (t - last < config.heartbeatSec * 1000) return false;
    lastHeartbeat.set(device.hash, t);
    await col('devices').doc(device.hash).update({ lastSeenAt: ts(new Date(t)) });
    return true;
  }

  // ───────── readings ─────────
  async function addReading(device, { moisture, temperature, ec, ph, nitrogen, phosphorus, potassium }) {
    const t = now();
    // 7-in-1 fields. Missing = null, so an old value never looks like a new reading.
    const soil = {
      ec: ec ?? null,
      ph: ph ?? null,
      nitrogen: nitrogen ?? null,
      phosphorus: phosphorus ?? null,
      potassium: potassium ?? null,
    };
    const nodeRef = col('sensor_nodes').doc(device.nodeId);
    let nodeUpdated = false;
    let logged = false;

    const lastNode = lastNodeWrite.get(device.nodeId) ?? 0;
    if (t.getTime() - lastNode >= config.nodeWriteSec * 1000) {
      try {
        await nodeRef.update({
          soilMoisture: moisture,
          temperature: temperature ?? null,
          ...soil,
          updatedAt: ts(t),
          simulated: false,
        });
      } catch (error) {
        if (error.code === 5 || error.code === 'not-found') {
          throw new ApiError(409, 'NODE_NOT_REGISTERED',
            `Sensor ${device.nodeId} is not on the map. Add it in the app first.`);
        }
        throw error;
      }
      lastNodeWrite.set(device.nodeId, t.getTime());
      nodeUpdated = true;
    }

    const lastLog = lastReadingLog.get(device.nodeId) ?? 0;
    if (t.getTime() - lastLog >= config.readingLogMin * 60 * 1000) {
      await col('sensor_readings').add({
        nodeId: device.nodeId,
        soilMoisture: moisture,
        temperature: temperature ?? null,
        humidity: null,
        ...soil,
        at: ts(t),
        simulated: false,
      });
      lastReadingLog.set(device.nodeId, t.getTime());
      logged = true;
    }
    return { nodeId: device.nodeId, nodeUpdated, logged };
  }

  // ───────── commands ─────────
  function pendingForZone(zoneId) {
    return [...openEvents.entries()]
      .filter(([, e]) => e.zoneId === zoneId && e.status === 'pending' && !e.simulated)
      .sort(([, a], [, b]) => (ms(a.requestedAt) ?? 0) - (ms(b.requestedAt) ?? 0));
  }

  // The device gets the oldest pending command for its zone. Asking again before it
  // acknowledges returns the same command, so a lost HTTP response never loses a command.
  async function nextCommand(device) {
    if (!device.zoneId) return null;
    for (const [id, e] of pendingForZone(device.zoneId)) {
      if (e.deviceCommandNo && e.deviceId !== device.deviceId) continue; // another valve in this zone took it
      if (e.deviceCommandNo) return { id: e.deviceCommandNo, durationMinutes: e.durationMinutes, status: 'Sent' };

      const eventRef = col('irrigation_events').doc(id);
      const counterRef = col('counters').doc('device_commands');
      const delivered = await db.runTransaction(async (tx) => {
        const [snap, counter] = [await tx.get(eventRef), await tx.get(counterRef)];
        const cur = snap.exists ? snap.data() : null;
        if (!cur || cur.status !== 'pending') return null;
        if (cur.deviceCommandNo) {
          return cur.deviceId === device.deviceId ? { no: cur.deviceCommandNo, minutes: cur.durationMinutes } : null;
        }
        const no = ((counter.exists && counter.data().next) || 0) + 1;
        tx.set(counterRef, { next: no }, { merge: true });
        tx.update(eventRef, { deviceCommandNo: no, deviceId: device.deviceId, deliveredAt: ts(now()) });
        return { no, minutes: cur.durationMinutes };
      });
      if (delivered) {
        // The listener may already hold the newer copy: only fill in what it lacks.
        const cached = openEvents.get(id) ?? e;
        openEvents.set(id, {
          ...cached,
          deviceCommandNo: cached.deviceCommandNo ?? delivered.no,
          deviceId: cached.deviceId ?? device.deviceId,
          deliveredAt: cached.deliveredAt ?? ts(now()),
        });
        return { id: delivered.no, durationMinutes: delivered.minutes, status: 'Sent' };
      }
    }
    return null;
  }

  const NEXT_STATUS = { Executing: 'running', Completed: 'done', Failed: 'failed' };
  const ALLOWED_FROM = { Executing: ['pending'], Completed: ['pending', 'running'], Failed: ['pending', 'running'] };

  async function ackCommand(device, commandNo, status, message) {
    const found = await col('irrigation_events').where('deviceCommandNo', '==', commandNo).limit(1).get();
    const doc = found.docs[0];
    if (!doc || doc.get('deviceId') !== device.deviceId) {
      throw new ApiError(404, 'COMMAND_NOT_FOUND', 'Command not found for this device.');
    }
    const settingsRef = col('settings').doc('irrigation');
    return db.runTransaction(async (tx) => {
      const [snap, settings] = [await tx.get(doc.ref), await tx.get(settingsRef)];
      const cur = snap.data();
      const target = NEXT_STATUS[status];
      if (cur.status === target) return { id: commandNo, status }; // repeated ack is harmless
      if (!ALLOWED_FROM[status].includes(cur.status)) {
        throw new ApiError(409, 'INVALID_TRANSITION', `Command is ${cur.status} and cannot become ${target}.`);
      }
      const t = ts(now());
      const patch = { status: target };
      if (status === 'Executing') patch.startedAt = t;
      if (status !== 'Executing') {
        patch.finishedAt = t;
        if (!cur.startedAt) patch.startedAt = t;
        if (message) patch.resultMessage = message;
      }
      if (status === 'Completed') {
        const flow = Number(settings.exists ? settings.data().flowLitersPerMinute : NaN);
        const lpm = Number.isFinite(flow) && flow > 0 ? flow : config.defaultFlowLitersPerMinute;
        patch.litersUsed = Math.round(cur.durationMinutes * lpm * 100) / 100;
      }
      tx.update(doc.ref, patch);
      return { id: commandNo, status };
    });
  }

  // ───────── safety net ─────────
  // Doesn't depend on the device behaving:
  //  - pending, nobody picked it up        -> failed (NOT_PICKED_UP)
  //  - picked up but never acknowledged    -> failed (NO_ACK)
  //  - running past duration + grace       -> failed (DEVICE_TIMEOUT)
  // Simulated commands belong to the app's simulator and are left alone.
  async function sweepOnce() {
    const t = now().getTime();
    const result = { expired: 0, unacked: 0, overrun: 0 };
    for (const [id, e] of [...openEvents.entries()]) {
      if (e.simulated) continue;
      let reason = null;
      if (e.status === 'pending' && !e.deliveredAt && ms(e.requestedAt) != null
          && ms(e.requestedAt) < t - config.pendingExpirySec * 1000) reason = 'NOT_PICKED_UP';
      else if (e.status === 'pending' && e.deliveredAt
          && ms(e.deliveredAt) < t - config.ackTimeoutSec * 1000) reason = 'NO_ACK';
      else if (e.status === 'running' && ms(e.startedAt) != null
          && ms(e.startedAt) + (e.durationMinutes * 60 + config.executionGraceSec) * 1000 < t) reason = 'DEVICE_TIMEOUT';
      if (!reason) continue;

      const ref = col('irrigation_events').doc(id);
      const changed = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists || snap.data().status !== e.status) return false; // moved on meanwhile
        tx.update(ref, { status: 'failed', finishedAt: ts(new Date(t)), resultMessage: reason });
        return true;
      });
      if (changed) {
        openEvents.delete(id);
        if (reason === 'NOT_PICKED_UP') result.expired++;
        else if (reason === 'NO_ACK') result.unacked++;
        else result.overrun++;
      }
    }
    return result;
  }

  async function ping() {
    await col('settings').doc('meta').get();
    if (listenerError) throw listenerError;
    return true;
  }

  // Used by the scheduler: don't start a zone that is already irrigating.
  const zoneBusy = (zoneId) => [...openEvents.values()].some((e) => e.zoneId === zoneId);

  return {
    startListening, stopListening, findDevice, heartbeat, addReading, nextCommand, ackCommand,
    sweepOnce, ping, zoneBusy,
    _openEvents: () => openEvents,
  };
}
