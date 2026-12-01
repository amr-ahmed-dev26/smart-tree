// Irrigation schedules (the "schedules" collection written by the app).
//
//   schedules/{id}  {zoneId, zoneName, times: ['06:00'], days: [1..7] (1 = Monday),
//                    durationMinutes, enabled, smartEt}
//
// Every run looks for schedule times that started in the last 5 minutes (local time
// of the farm, SCHEDULE_TZ, default Africa/Cairo) and creates the irrigation order.
// The order id is fixed per slot (sch_<scheduleId>_<yyyyMMddHHmm>) and created with
// create(), so the server and the manager's app can both run schedules without ever
// irrigating twice.
//
// "Smart" schedules: skipped if rain is expected or the zone is already wet (>= 45 %),
// otherwise the duration is scaled by today's evapotranspiration (ET0 / 5 mm, 0.5x–1.6x).

const WINDOW_MIN = 5;
const WET_PERCENT = 45;
const MAX_MINUTES = 45;
const STALE_MS = 3 * 60 * 60 * 1000;
// Average ET0 per month around Cairo (mm/day), used when the weather service is down.
const MONTHLY_ET0 = [2.5, 3.2, 4.4, 5.8, 7.0, 7.8, 7.6, 7.0, 6.0, 4.6, 3.2, 2.5];
const WEEKDAYS = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };

const pad = (n) => String(n).padStart(2, '0');

export function localParts(date, timeZone) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en-GB', {
    timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', weekday: 'short', hourCycle: 'h23',
  }).formatToParts(date).map((p) => [p.type, p.value]));
  return {
    year: Number(parts.year), month: Number(parts.month), day: Number(parts.day),
    hour: Number(parts.hour), minute: Number(parts.minute), weekday: WEEKDAYS[parts.weekday],
  };
}

export function parseTime(text) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(text).trim());
  if (!m) return null;
  const h = Number(m[1]); const mi = Number(m[2]);
  return h > 23 || mi > 59 ? null : { h, m: mi };
}

// Ray casting; polygon = [{lat, lon}, ...].
export function insidePolygon(lat, lon, polygon) {
  let inside = false;
  for (let i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    const a = polygon[i]; const b = polygon[j];
    if ((a.lat > lat) !== (b.lat > lat)
        && lon < ((b.lon - a.lon) * (lat - a.lat)) / (b.lat - a.lat) + a.lon) inside = !inside;
  }
  return inside;
}

function distanceMeters(lat1, lon1, lat2, lon2) {
  const r = 6371000; const rad = Math.PI / 180;
  const dLat = (lat2 - lat1) * rad; const dLon = (lon2 - lon1) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * r * Math.asin(Math.sqrt(h));
}

function inZone(zone, lat, lon) {
  if (Array.isArray(zone.polygon) && zone.polygon.length >= 3) return insidePolygon(lat, lon, zone.polygon);
  return distanceMeters(zone.latitude, zone.longitude, lat, lon) <= (zone.radiusMeters ?? 0);
}

export function createScheduler({
  db, FieldValue, now = () => new Date(), timeZone = 'Africa/Cairo',
  getWeather = async () => null, isZoneBusy = () => false, log = () => {},
}) {
  const col = (name) => db.collection(name);
  const fired = new Set();
  const ms = (v) => (v == null ? null : typeof v.toMillis === 'function' ? v.toMillis() : new Date(v).getTime());

  async function zoneMoisture(zone) {
    const t = now().getTime();
    const snap = await col('sensor_nodes').get();
    const values = [];
    for (const doc of snap.docs) {
      const n = doc.data();
      if (typeof n.soilMoisture !== 'number' || typeof n.lat !== 'number') continue;
      const at = ms(n.updatedAt);
      if (at == null || t - at > STALE_MS) continue;
      if (inZone(zone, n.lat, n.lon)) values.push(n.soilMoisture);
    }
    return values.length ? values.reduce((a, b) => a + b, 0) / values.length : null;
  }

  async function runOnce() {
    const result = { created: 0, skipped: [] };
    const current = now();
    const local = localParts(current, timeZone);
    const nowMin = local.hour * 60 + local.minute;
    const snap = await col('schedules').where('enabled', '==', true).get();

    for (const doc of snap.docs) {
      const s = doc.data();
      if (!Array.isArray(s.days) || !s.days.includes(local.weekday)) continue;
      for (const text of s.times ?? []) {
        const p = parseTime(text);
        if (!p) continue;
        const late = nowMin - (p.h * 60 + p.m);
        if (late < 0 || late >= WINDOW_MIN) continue;
        const id = `sch_${doc.id}_${local.year}${pad(local.month)}${pad(local.day)}${pad(p.h)}${pad(p.m)}`;
        if (fired.has(id)) continue;
        fired.add(id);

        const zoneSnap = await col('zones').doc(s.zoneId).get();
        if (!zoneSnap.exists) { result.skipped.push({ id, reason: 'zone not found' }); continue; }
        const zone = zoneSnap.data();
        if (isZoneBusy(s.zoneId)) { result.skipped.push({ id, reason: 'already irrigating' }); continue; }

        let minutes = Math.min(Math.max(Number(s.durationMinutes) || 1, 1), MAX_MINUTES);
        if (s.smartEt !== false) {
          const weather = await getWeather(zone.latitude, zone.longitude).catch(() => null);
          if (weather?.rainExpected) { result.skipped.push({ id, reason: 'rain expected' }); continue; }
          const m = await zoneMoisture(zone);
          if (m != null && m >= WET_PERCENT) { result.skipped.push({ id, reason: `soil already wet (${Math.round(m)}%)` }); continue; }
          const et0 = weather?.et0Mm > 0 ? weather.et0Mm : MONTHLY_ET0[local.month - 1];
          const factor = Math.min(Math.max(et0 / 5, 0.5), 1.6);
          minutes = Math.min(Math.max(Math.round(minutes * factor), 1), MAX_MINUTES);
        }

        try {
          await col('irrigation_events').doc(id).create({
            zoneId: s.zoneId,
            zoneName: zone.name ?? s.zoneName ?? 'Zone',
            durationMinutes: minutes,
            status: 'pending',
            requestedAt: FieldValue.serverTimestamp(),
            requestedBy: 'server-schedule',
            source: 'schedule',
            simulated: false,
          });
          result.created++;
          log(`Schedule ${doc.id}: ${zone.name ?? s.zoneId} for ${minutes} min`);
        } catch (error) {
          // 6 = ALREADY_EXISTS: the manager's app created this slot first.
          if (error?.code === 6 || /already exists/i.test(error?.message ?? '')) {
            result.skipped.push({ id, reason: 'already created' });
          } else {
            fired.delete(id); // try again on the next run
            throw error;
          }
        }
      }
    }
    if (fired.size > 5000) fired.clear();
    return result;
  }

  return { runOnce };
}

// Open-Meteo (free, no key), cached 30 minutes per place.
export function createWeatherFetcher({ fetchImpl = globalThis.fetch } = {}) {
  const cache = new Map();
  return async function getWeather(lat, lon) {
    const key = `${lat.toFixed(2)},${lon.toFixed(2)}`;
    const hit = cache.get(key);
    if (hit && Date.now() - hit.at < 30 * 60 * 1000) return hit.value;
    let value = null;
    try {
      const url = new URL('https://api.open-meteo.com/v1/forecast');
      url.search = new URLSearchParams({
        latitude: lat.toFixed(4), longitude: lon.toFixed(4), forecast_days: '1', timezone: 'auto',
        daily: 'precipitation_sum,precipitation_probability_max,et0_fao_evapotranspiration',
      }).toString();
      const res = await fetchImpl(url, { signal: AbortSignal.timeout(8000) });
      if (res.ok) {
        const d = (await res.json()).daily ?? {};
        const first = (k) => (Array.isArray(d[k]) && typeof d[k][0] === 'number' ? d[k][0] : null);
        const mm = first('precipitation_sum') ?? 0;
        const prob = first('precipitation_probability_max') ?? 0;
        value = { rainExpected: mm >= 2 || prob >= 60, et0Mm: first('et0_fao_evapotranspiration') };
      }
    } catch { /* weather is optional */ }
    cache.set(key, { at: Date.now(), value });
    return value;
  };
}
