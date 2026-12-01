// Pretends to be the ESP32: sends moisture, polls for irrigation commands,
// acknowledges them, "irrigates" and reports completion.
//   npm run simulate-device
// Optional env: API_URL (default http://localhost:3000), DEVICE_KEY,
//   START_MOISTURE (default 28), SECONDS_PER_MINUTE (default 60; use 5 for a quick run)
const API = process.env.API_URL ?? 'http://localhost:3000';
const KEY = process.env.DEVICE_KEY ?? 'gs_demo_device_key_001';
const SECONDS_PER_MINUTE = Number(process.env.SECONDS_PER_MINUTE ?? 60);
let moisture = Number(process.env.START_MOISTURE ?? 28);
let irrigating = null; // { id, endsAt }
let pendingAck = null; // { id, status }

const log = (msg) => console.log(`${new Date().toLocaleTimeString()}  ${msg}`);

async function call(method, path, body) {
  const res = await fetch(`${API}/api/device${path}`, {
    method,
    headers: { 'X-Device-Key': KEY, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await res.json().catch(() => ({}));
  return { status: res.status, json };
}

async function sendReading() {
  moisture = Math.max(5, Math.min(95, moisture + (irrigating ? 2.5 : -0.3)));
  // Same body as the 7-in-1 firmware (EC/pH/NPK drift a little so the map has something to show).
  const jitter = (v, d) => Number((v + (Math.random() - 0.5) * d).toFixed(2));
  const r = await call('POST', '/readings', {
    moisture: Number(moisture.toFixed(1)), temperature: 27.5,
    ec: Math.round(jitter(850, 120)), ph: jitter(7.4, 0.3),
    nitrogen: Math.round(jitter(40, 8)), phosphorus: Math.round(jitter(18, 4)), potassium: Math.round(jitter(130, 20)),
  });
  log(`reading  moisture=${moisture.toFixed(1)}%  -> HTTP ${r.status}`);
}

async function tick() {
  if (pendingAck) {
    const r = await call('POST', `/commands/${pendingAck.id}/ack`, { status: pendingAck.status });
    log(`ack ${pendingAck.status}  -> HTTP ${r.status}`);
    if (r.status < 500) pendingAck = null;
    return;
  }
  if (irrigating) {
    if (Date.now() >= irrigating.endsAt) {
      log(`VALVE/LED OFF (command ${irrigating.id} finished)`);
      pendingAck = { id: irrigating.id, status: 'Completed' };
      irrigating = null;
    }
    return;
  }
  const r = await call('GET', '/commands/next');
  const cmd = r.json?.data;
  if (!cmd) return;
  log(`command ${cmd.id} received: irrigate ${cmd.durationMinutes} min`);
  const ack = await call('POST', `/commands/${cmd.id}/ack`, { status: 'Executing' });
  if (ack.status !== 200) { log(`cannot start (HTTP ${ack.status}), skipping`); return; }
  log('VALVE/LED ON');
  irrigating = { id: cmd.id, endsAt: Date.now() + cmd.durationMinutes * SECONDS_PER_MINUTE * 1000 };
}

log(`Simulated device -> ${API}`);
let n = 0;
setInterval(async () => {
  try {
    if (n % 3 === 0) await sendReading(); // reading every ~6 s
    await tick();                          // poll every 2 s
  } catch (error) {
    log(`error: ${error.message}`);
  }
  n += 1;
}, 2000);
