import { randomUUID } from 'node:crypto';

import { logEvent, safeErrorType, withLogContext } from '../../infrastructure/observability/logger';

const problemCodes = new WeakMap<Response, string>();

export function recordProblemCode(response: Response, code: string): Response {
  problemCodes.set(response, code);
  return response;
}

/** Route templates keep IDs and query parameters out of logs. */
export function withRequestLogging<T extends unknown[]>(
  route: string,
  handler: (...args: T) => Response | Promise<Response>,
): (...args: T) => Promise<Response> {
  return (...args: T) => {
    const request = args[0] instanceof Request ? args[0] : undefined;
    const requestId = randomUUID();
    const method = request?.method ?? 'GET';
    return withLogContext({ requestId, route, method }, async () => {
      const start = performance.now();
      try {
        const response = await handler(...args);
        const status = response.status;
        const durationMs = Math.round(performance.now() - start);
        const code = problemCodes.get(response);
        logEvent(status >= 500 ? 'error' : status >= 400 ? 'warn' : 'info', 'http.request', {
          status, durationMs, code,
        });
        response.headers.set('x-request-id', requestId);
        return response;
      } catch (error) {
        logEvent('error', 'http.unhandled', {
          status: 500, durationMs: Math.round(performance.now() - start), errorType: safeErrorType(error),
        });
        throw error;
      }
    });
  };
}