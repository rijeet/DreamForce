import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { skipPlanOccurrenceSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { skipPlanOccurrence } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser, requireUuid } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ id: string }> };

async function handlePATCH(request: Request, { params }: Context) {
  try {
    const user = await requireAuthenticatedUser(request);
    const id = requireUuid((await params).id);
    const input = await parseJson(request, skipPlanOccurrenceSchema);
    if (input.state === 'skipped') await skipPlanOccurrence(user.userId, id);
    return NextResponse.json({ id, state: input.state });
  } catch (error) {
    return problemResponse(error);
  }
}

export const PATCH = withRequestLogging('/v1/plan-occurrences/[id]', handlePATCH);
