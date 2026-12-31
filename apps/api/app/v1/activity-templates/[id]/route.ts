import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { patchActivityTemplateSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { archiveActivity, patchActivity } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser, requireUuid } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ id: string }> };
async function handlePATCH(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); return NextResponse.json(await patchActivity(user.userId, id, await parseJson(request, patchActivityTemplateSchema))); } catch (error) { return problemResponse(error); } }
async function handleDELETE(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); await archiveActivity(user.userId, id); return new NextResponse(null, { status: 204 }); } catch (error) { return problemResponse(error); } }

export const PATCH = withRequestLogging('/v1/activity-templates/[id]', handlePATCH);
export const DELETE = withRequestLogging('/v1/activity-templates/[id]', handleDELETE);
