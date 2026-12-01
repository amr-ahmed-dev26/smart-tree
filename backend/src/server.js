import { createApp } from './app.js';
import { loadServerConfig } from './config.js';
import { initFirebase } from './firebase.js';
import { createStore } from './store.js';
import { createScheduler, createWeatherFetcher } from './schedules.js';

const config = loadServerConfig();
const { db, FieldValue, Timestamp } = initFirebase(config.firebase);
const store = createStore({ db, FieldValue, Timestamp, config: config.irrigation });
store.startListening();

const scheduler = createScheduler({
  db, FieldValue,
  timeZone: process.env.SCHEDULE_TZ || 'Africa/Cairo',
  getWeather: createWeatherFetcher(),
  isZoneBusy: store.zoneBusy,
  log: (msg) => console.log(msg),
});

const app = createApp({ store, allowedOrigins: config.allowedOrigins });
const server = app.listen(config.port, () => console.log(`GreenSense API listening on :${config.port}`));

// Closes stuck irrigation commands even if the device misbehaves.
const sweeper = setInterval(async () => {
  try {
    const result = await store.sweepOnce();
    if (result.expired || result.unacked || result.overrun) console.log('Sweeper:', result);
  } catch (error) {
    console.error('Sweeper failed:', error.message);
  }
  try {
    const s = await scheduler.runOnce();
    if (s.skipped.length) console.log('Schedules skipped:', s.skipped);
  } catch (error) {
    console.error('Scheduler failed:', error.message);
  }
}, 15_000);

function shutdown(signal) {
  console.log(`${signal} received; shutting down.`);
  clearInterval(sweeper);
  store.stopListening();
  setTimeout(() => process.exit(1), 10_000).unref(); // do not hang on open connections
  server.close(() => process.exit(0));
}
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('unhandledRejection', (reason) => console.error('Unhandled rejection:', reason));
