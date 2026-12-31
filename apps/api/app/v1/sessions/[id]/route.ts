import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { getFocusSession } from '@/src/application/mvp/mvp-service';
import { problemResponse, requireAuthenticatedUser, requireUuid } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ id: string }> };
async function handleGET(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); return NextResponse.json(await getFocusSession(user.userId, id)); } catch (error) { return problemResponse(error); } }

export const GET = withRequestLogging('/v1/sessions/[id]', handleGET);
