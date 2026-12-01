import cors from 'cors';
import express from 'express';
import rateLimit from 'express-rate-limit';
import helmet from 'helmet';
import pinoHttp from 'pino-http';
import { randomUUID } from 'node:crypto';
import { ApiError } from './errors.js';
import deviceRouter from './routes/device.js';

// The Flutter app talks to Firestore directly (protected by firestore.rules).
// This server is for what can't live in the app: the ESP32 devices, and the
// safety net that closes stuck irrigation commands.
export function createApp({ store, allowedOrigins = [] }) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', 1);
  app.locals.store = store;
  app.use((req, res, next) => { req.id = randomUUID(); res.setHeader('X-Request-Id', req.id); next(); });
  app.use(pinoHttp({
    level: process.env.LOG_LEVEL ?? 'info',
    genReqId: (req) => req.id,
    redact: ['req.headers.authorization', 'req.headers["x-device-key"]', 'req.headers.cookie', 'res.headers.set-cookie'],
  }));
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'same-site' } }));
  app.use(cors({ origin: allowedOrigins, methods: ['GET', 'POST'], allowedHeaders: ['Content-Type', 'X-Device-Key'], maxAge: 600 }));
  app.use(express.json({ limit: '32kb', strict: true }));

  app.get('/api/health', async (_req, res) => {
    try {
      await store.ping();
      res.json({ status: 'ok', firestore: 'up' });
    } catch {
      res.status(503).json({ status: 'degraded', firestore: 'down' });
    }
  });

  // Devices poll often, so they get a roomier limit.
  app.use('/api/device', rateLimit({ windowMs: 60_000, limit: 300, standardHeaders: 'draft-8', legacyHeaders: false }), deviceRouter);

  app.use((_req, _res, next) => next(new ApiError(404, 'NOT_FOUND', 'Route not found.')));
  app.use((error, req, res, _next) => {
    let status = 500;
    let code = 'INTERNAL_ERROR';
    let message = 'Unexpected server error.';
    if (error instanceof ApiError) {
      ({ status, code, message } = error);
    } else if (error.type === 'entity.parse.failed') {
      status = 400; code = 'INVALID_JSON'; message = 'Request body is not valid JSON.';
    } else if (error.type === 'entity.too.large') {
      status = 413; code = 'PAYLOAD_TOO_LARGE'; message = 'Request body is too large.';
    }
    if (status >= 500) req.log?.error({ err: error, requestId: req.id }, 'Request failed');
    res.status(status).json({ error: { code, message, requestId: req.id } });
  });
  return app;
}
