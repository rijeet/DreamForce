import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { createHash, timingSafeEqual } from 'node:crypto';

import { NextResponse } from 'next/server';

import { finalizeAllDueAccountDeletions, removeExpiredIdempotencyRecords } from '@/src/application/account/account-deletion';
import { readServerEnvironment } from '@/src/infrastructure/env';
import { HttpProblem, problemResponse } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const digest = (value: string) => createHash('sha256').update(value).digest();

/** Called daily by Vercel Cron, which sends CRON_SECRET as a bearer token. */
async function handleGET(request: Request) {
  try {
    const secret = readServerEnvironment().CRON_SECRET;
    const presented = request.headers.get('authorization') ?? '';
    if (!secret || !timingSafeEqual(digest(presented), digest(`Bearer ${secret}`))) {
      throw new HttpProblem(401, 'CRON_SECRET_INVALID');
    }
    const deletedAccounts = await finalizeAllDueAccountDeletions();
    await removeExpiredIdempotencyRecords();
    return NextResponse.json({ deletedAccounts });
  } catch (error) {
    return problemResponse(error);
  }
}

export const GET = withRequestLogging('/v1/jobs/cleanup', handleGET);
