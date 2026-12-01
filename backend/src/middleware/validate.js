import { ApiError } from '../errors.js';

export function validate(schema, source = 'body') {
  return (req, _res, next) => {
    const result = schema.safeParse(req[source]);
    if (!result.success) {
      return next(new ApiError(400, 'VALIDATION_ERROR', 'Invalid request data.'));
    }
    req.validated ??= {};
    req.validated[source] = result.data;
    next();
  };
}
