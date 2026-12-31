import { NextResponse } from 'next/server';

import { getCurrentPlanDay } from '@/src/application/mvp/mvp-service';
import { problemResponse, requireAuthenticatedUser, requireLocalDate } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';

export async function GET(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    const localDate = requireLocalDate(new URL(request.url).searchParams.get('localDate'));
    return NextResponse.json(await getCurrentPlanDay(user.userId, localDate));
  } catch (error) {
    return problemResponse(error);
  }
}
