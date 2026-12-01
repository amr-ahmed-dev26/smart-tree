# GreenSense API (Firestore)

The Flutter app reads and writes Firestore directly; `firebase/firestore.rules` decides who may do what.
This server does the parts that can't live in the app:

- **ESP32 devices**: readings in, irrigation commands out, acknowledgements back (same HTTP contract as before, so the firmware is unchanged).
- **Safety net**: closes irrigation commands that no device picked up, never acknowledged, or ran too long.
- **Admin scripts**: give roles, create and revoke device keys, set up the demo.

It uses Firebase Admin, which bypasses the Security Rules. The service-account key stays in `.env` on this server only.

## Setup

1. Firebase Console → Project settings → Service accounts → **Generate new private key**.
2. `copy .env.example .env` and fill `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`, `ALLOWED_ORIGINS`.
3. ```powershell
   npm install
   npm run dev
   curl http://localhost:3000/api/health      # {"status":"ok","firestore":"up"}
   ```

## Scripts

| Command | What it does |
|---|---|
| `npm run set-role -- <email> <manager\|supervisor\|technician>` | Gives a staff member a role (use it once for the first manager) |
| `npm run seed-demo` | 4 irrigation zones, a sensor on the map and a demo device |
| `npm run simulate-device` | Pretends to be an ESP32 (uses the demo device) |
| `npm run create-device -- <nodeId> [zoneId\|-] [name]` | Key for a real ESP32 (shown once) |
| `npm run revoke-device -- <deviceId>` | Stops a key from working |
| `npm test` | Tests (in-memory Firestore, no key needed) |

## Device contract (header `X-Device-Key`)

- `POST /api/device/readings` `{moisture, temperature?}`
- `GET  /api/device/commands/next` → `{data: null}` or `{data: {id, durationMinutes, status: "Sent"}}`
- `POST /api/device/commands/:id/ack` `{status: Executing|Completed|Failed, message?}`

`id` is a small number (the ESP32 keeps it in a 32-bit `long`); the server maps it to the Firestore command.
Status in the app: `pending` → `running` (Executing) → `done` (Completed) or `failed`.

## Free-plan limits

Firestore's free plan allows 20,000 writes and 50,000 reads a day. The ESP32 sends a reading every 10 s and polls every 3 s, so the server:

- writes the live value at most every 30 s, the chart history every 10 min, the heartbeat every minute;
- keeps open commands in memory through one Firestore listener, so polling costs no reads;
- caches device keys for a minute.

All of these are in `.env.example`.
