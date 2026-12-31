import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { getCurrentFocusSession } from '@/src/application/mvp/mvp-service';
import { problemResponse, requireAuthenticatedUser } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handleGET(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    return NextResponse.json(await getCurrentFocusSession(user.userId));
  } catch (error) {
    return problemResponse(error);
  }
}

export const GET = withRequestLogging('/v1/sessions/current', handleGET);
