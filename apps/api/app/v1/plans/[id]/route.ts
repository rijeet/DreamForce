import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { updateWeeklyPlanSchema } from '@dream-force/api-contract';
import { getPlan, updatePlan } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser, requireUuid } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ id: string }> };
async function handleGET(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); return NextResponse.json(await getPlan(user.userId, id)); } catch (error) { return problemResponse(error); } }
async function handlePUT(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const id = requireUuid((await params).id); return NextResponse.json(await updatePlan(user.userId, id, await parseJson(request, updateWeeklyPlanSchema))); } catch (error) { return problemResponse(error); } }

export const GET = withRequestLogging('/v1/plans/[id]', handleGET);
export const PUT = withRequestLogging('/v1/plans/[id]', handlePUT);
