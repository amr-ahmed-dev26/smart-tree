import { Router } from 'express';
import { z } from 'zod';
import { ApiError } from '../errors.js';
import { authenticateDevice } from '../middleware/device.js';
import { validate } from '../middleware/validate.js';

// Device contract (same as before, so the ESP32 firmware does not change).
// All calls need the header  X-Device-Key: <key>
//   POST /api/device/readings            {moisture, temperature?, ec?, ph?, nitrogen?, phosphorus?, potassium?}
//        (the 7-in-1 fields are optional: an old board that sends only moisture still works)
//   GET  /api/device/commands/next       -> {data: null} or {data: {id, durationMinutes, status}}
//   POST /api/device/commands/:id/ack    {status: Executing|Completed|Failed, message?}
const router = Router();
router.use(authenticateDevice);

const readingSchema = z.object({
  moisture: z.number().min(0).max(100),
  temperature: z.number().min(-40).max(85).optional(),
  ec: z.number().min(0).max(20000).optional(),          // uS/cm
  ph: z.number().min(0).max(14).optional(),
  nitrogen: z.number().min(0).max(2000).optional(),     // mg/kg
  phosphorus: z.number().min(0).max(2000).optional(),
  potassium: z.number().min(0).max(2000).optional(),
}).strict();

const ackSchema = z.object({
  status: z.enum(['Executing', 'Completed', 'Failed']),
  message: z.string().trim().max(200).optional(),
}).strict();

router.post('/readings', validate(readingSchema), async (req, res, next) => {
  try {
    const result = await req.app.locals.store.addReading(req.device, req.validated.body);
    res.status(201).json({ data: result });
  } catch (error) { next(error); }
});

router.get('/commands/next', async (req, res, next) => {
  try {
    res.json({ data: await req.app.locals.store.nextCommand(req.device) });
  } catch (error) { next(error); }
});

router.post('/commands/:commandId/ack', validate(ackSchema), async (req, res, next) => {
  try {
    const commandNo = Number(req.params.commandId);
    if (!Number.isSafeInteger(commandNo) || commandNo < 1) {
      throw new ApiError(400, 'INVALID_COMMAND', 'A valid command ID is required.');
    }
    const { status, message } = req.validated.body;
    res.json({ data: await req.app.locals.store.ackCommand(req.device, commandNo, status, message) });
  } catch (error) { next(error); }
});

export default router;
