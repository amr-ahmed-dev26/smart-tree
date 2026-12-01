import 'dotenv/config';

const required = (name) => {
  const value = process.env[name];
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
};

const nonNegativeInt = (name, fallback) => {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isInteger(value) || value < 0) throw new Error(`${name} must be a non-negative integer`);
  return value;
};

const parseOrigins = (value) => value.split(',').map((origin) => origin.trim()).filter(Boolean);

// Irrigation and quota settings. Kept separate from Firebase credentials so the
// tests (and the scripts) can use them without a service account.
export const irrigationConfig = Object.freeze({
  // Pending commands no device picked up are marked failed after this long.
  pendingExpirySec: nonNegativeInt('PENDING_EXPIRY_SEC', 120),
  // A device that fetched a command but never acknowledged it.
  ackTimeoutSec: nonNegativeInt('ACK_TIMEOUT_SEC', 60),
  // Extra time after the requested duration before the server gives up on a running command.
  executionGraceSec: nonNegativeInt('EXECUTION_GRACE_SEC', 30),
  // Firestore's free plan allows 20,000 writes a day, and the ESP32 sends a reading
  // every 10 s. So the live value on sensor_nodes is written at most this often...
  nodeWriteSec: nonNegativeInt('NODE_WRITE_SEC', 30),
  // ...the history (sensor_readings, for the charts) at most this often...
  readingLogMin: nonNegativeInt('READING_LOG_MIN', 10),
  // ...and the device heartbeat (devices/{id}.lastSeenAt) at most this often.
  heartbeatSec: nonNegativeInt('HEARTBEAT_SEC', 60),
  // Device keys are looked up once and cached this long (saves a read per request).
  deviceCacheSec: nonNegativeInt('DEVICE_CACHE_SEC', 60),
  // Used to estimate liters when the device reports Completed.
  defaultFlowLitersPerMinute: nonNegativeInt('DEFAULT_FLOW_LPM', 20),
});

// Full server config (needs the service account unless the Firestore emulator is used).
export function loadServerConfig() {
  const emulator = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
  return Object.freeze({
    env: process.env.NODE_ENV ?? 'development',
    port: Number(process.env.PORT ?? 3000),
    allowedOrigins: parseOrigins(required('ALLOWED_ORIGINS')),
    firebase: emulator
      ? { projectId: required('FIREBASE_PROJECT_ID'), emulator: true }
      : {
          projectId: required('FIREBASE_PROJECT_ID'),
          clientEmail: required('FIREBASE_CLIENT_EMAIL'),
          privateKey: required('FIREBASE_PRIVATE_KEY').replace(/\\n/g, '\n'),
        },
    irrigation: irrigationConfig,
  });
}
