import { ApiError } from '../errors.js';

// Devices authenticate with a long random key in the X-Device-Key header.
// Only the SHA-256 of the key is stored (it is the document id in devices/).
// Each call is also a heartbeat (devices/{id}.lastSeenAt, written at most once a minute).
export async function authenticateDevice(req, _res, next) {
  try {
    const key = req.get('x-device-key') ?? '';
    if (key.length < 16 || key.length > 200) {
      throw new ApiError(401, 'DEVICE_AUTH_REQUIRED', 'A valid X-Device-Key header is required.');
    }
    const store = req.app.locals.store;
    const device = await store.findDevice(key);
    if (!device) throw new ApiError(401, 'DEVICE_AUTH_REQUIRED', 'Unknown or revoked device key.');
    await store.heartbeat(device);
    req.device = device;
    next();
  } catch (error) {
    next(error);
  }
}
