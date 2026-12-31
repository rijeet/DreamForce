import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { sessionEventSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { submitSessionEvent } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser, requireUuid } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ id: string }> };
async function handlePOST(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); return NextResponse.json(await submitSessionEvent(user.userId, id, await parseJson(request, sessionEventSchema))); } catch (error) { return problemResponse(error); } }

export const POST = withRequestLogging('/v1/sessions/[id]/events', handlePOST);
