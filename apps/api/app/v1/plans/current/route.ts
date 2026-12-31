import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { getCurrentPlanDay } from '@/src/application/mvp/mvp-service';
import { problemResponse, requireAuthenticatedUser, requireLocalDate } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handleGET(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    const localDate = requireLocalDate(new URL(request.url).searchParams.get('localDate'));
    return NextResponse.json(await getCurrentPlanDay(user.userId, localDate));
  } catch (error) {
    return problemResponse(error);
  }
}

export const GET = withRequestLogging('/v1/plans/current', handleGET);
