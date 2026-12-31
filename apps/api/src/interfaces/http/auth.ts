import { ZodError, z } from 'zod';
import { NextResponse } from 'next/server';

import { AuthenticationError, authenticateAccessToken } from '../../application/auth/auth-service';
import { consumeRateLimits, type RateLimit } from '../../infrastructure/cache/rate-limit';
import { logEvent, safeErrorType } from '../../infrastructure/observability/logger';
import { recordProblemCode } from './request-logging';

function describeValidationIssues(error: ZodError) {
  const output: Array<{ field: string; message: string }> = [];
  const visit = (issues: ZodError['issues']) => {
    for (const issue of issues) {
      if (issue.code === 'invalid_union') {
        for (const alternative of issue.unionErrors) visit(alternative.issues);
      } else {
        output.push({ field: issue.path.join('.') || '(body)', message: issue.message });
      }
    }
  };
  visit(error.issues);
  return output;
}

export async function parseJson(request: Request, schema: z.ZodType) {
  try {
    return schema.parse(await request.json());
  } catch (error) {
    if (error instanceof ZodError || error instanceof SyntaxError) {
      const issues = error instanceof ZodError
        ? describeValidationIssues(error)
        : [{ field: '(body)', message: 'Request body must be valid JSON.' }];
      throw new HttpProblem(400, 'INVALID_REQUEST', issues);
    }
    throw error;
  }
}

/** Validates a date from the URL, so a bad one is a client error, not a database error. */
export function requireLocalDate(value: string | null) {
  const parsed = z.string().date().safeParse(value);
  if (!parsed.success) throw new HttpProblem(400, 'INVALID_LOCAL_DATE');
  return parsed.data;
}

export function requireUuid(value: string) {
  const parsed = z.string().uuid().safeParse(value);
  if (!parsed.success) throw new HttpProblem(400, 'INVALID_ID');
  return parsed.data;
}

/** Vercel sets x-forwarded-for itself, so callers cannot choose the first address. */
export function clientAddress(request: Request) {
  return request.headers.get('x-forwarded-for')?.split(',')[0].trim() || 'unknown';
}

export async function enforceRateLimits(limits: RateLimit[]) {
  const retryAfter = await consumeRateLimits(limits);
  if (retryAfter !== null) throw new HttpProblem(429, 'RATE_LIMITED', undefined, { 'retry-after': String(retryAfter) });
}

export async function requireAuthenticatedUser(request: Request) {
  const authorization = request.headers.get('authorization');
  if (!authorization?.startsWith('Bearer ')) throw new HttpProblem(401, 'ACCESS_TOKEN_MISSING');
  try {
    return await authenticateAccessToken(authorization.slice('Bearer '.length));
  } catch (error) {
    if (error instanceof AuthenticationError) throw new HttpProblem(401, error.code);
    throw error;
  }
}

export async function requireAdmin(request: Request) {
  const identity = await requireAuthenticatedUser(request);
  if (identity.role !== 'admin') throw new HttpProblem(403, 'ADMIN_ROLE_REQUIRED');
  return identity;
}

export function problemResponse(error: unknown) {
  if (error instanceof HttpProblem) return error.response();
  if (error instanceof AuthenticationError) return new HttpProblem(error.status, error.code).response();
  if (error instanceof ZodError) {
    const issues = describeValidationIssues(error);
    return new HttpProblem(500, 'INVALID_API_RESPONSE', issues).response();
  }
  logEvent('error', 'api.unhandled_error', { errorType: safeErrorType(error) });
  return new HttpProblem(500, 'INTERNAL_ERROR').response();
}

export class HttpProblem extends Error {
  constructor(readonly status: number, readonly code: string, readonly issues?: Array<{field: string; message: string}>, readonly headers?: Record<string, string>) {
    super(code);
  }

  response() {
    const response = NextResponse.json(
      { type: `https://dreamforce.app/problems/${this.code.toLowerCase()}`, title: this.code, status: this.status, code: this.code, ...(this.issues ? { issues: this.issues } : {}) },
      { status: this.status, headers: { ...this.headers, 'content-type': 'application/problem+json' } },
    );
    return recordProblemCode(response, this.code);
  }
}
