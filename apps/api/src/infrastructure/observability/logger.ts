import { AsyncLocalStorage } from 'node:async_hooks';
import { after } from 'next/server';

type LogContext = { requestId: string; route: string; method: string };
type LogFields = Record<string, string | number | boolean | undefined>;

const context = new AsyncLocalStorage<LogContext>();

export function withLogContext<T>(value: LogContext, action: () => T): T {
  return context.run(value, action);
}

/** Emit a JSON line to the console and optionally forward it to New Relic. Pass only non-sensitive fields. */
export function logEvent(level: 'info' | 'warn' | 'error', event: string, fields: LogFields = {}) {
  const attributes = { ...context.getStore(), ...fields };
  const entry = JSON.stringify({
    timestamp: new Date().toISOString(),
    service: 'dream-force-api',
    environment: process.env.VERCEL_ENV ?? process.env.NODE_ENV ?? 'development',
    level,
    event,
    ...attributes,
  });
  const licenseKey = process.env.NEW_RELIC_LICENSE_KEY;
  const appName = process.env.NEW_RELIC_APP_NAME;
  if (licenseKey && appName) {
    // Vercel keeps the invocation alive for after() work. Logging is best-effort.
    try {
      after(async () => {
        try {
          const endpoint = process.env.NEW_RELIC_REGION === 'EU'
            ? 'https://log-api.eu.newrelic.com/log/v1'
            : process.env.NEW_RELIC_REGION === 'JP'
              ? 'https://log-api.jp.nr-data.net/log/v1'
              : 'https://log-api.newrelic.com/log/v1';
          const response = await fetch(endpoint, {
            method: 'POST',
            headers: { 'content-type': 'application/json', 'Api-Key': licenseKey },
            body: JSON.stringify([{
              common: { attributes: { service: 'dream-force-api', appName, environment: process.env.VERCEL_ENV ?? process.env.NODE_ENV ?? 'development' } },
              logs: [{ timestamp: Date.now(), message: event, attributes: { level, event, ...attributes } }],
            }]),
            signal: AbortSignal.timeout(2500),
          });
          if (!response.ok) console.warn(JSON.stringify({ event: 'new_relic.delivery_failed', status: response.status }));
        } catch {
          console.warn(JSON.stringify({ event: 'new_relic.delivery_failed' }));
        }
      });
    } catch {
      // Calls outside a Next.js request still appear in the platform console.
    }
  }
  if (level === 'error') console.error(entry);
  else if (level === 'warn') console.warn(entry);
  else console.log(entry);
}

/** Error messages and stacks can contain SQL, credentials or user data. */
export function safeErrorType(error: unknown): string {
  if (!(error instanceof Error)) return 'UnknownError';
  const allowed = new Set(['Error', 'TypeError', 'RangeError', 'SyntaxError', 'JWKSTimeout', 'JWKSNoMatchingKey', 'JWTClaimValidationFailed', 'JWTExpired', 'JWSInvalid', 'JWSSignatureVerificationFailed']);
  return allowed.has(error.name) ? error.name : 'Error';
}