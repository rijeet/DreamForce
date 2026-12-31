import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { weeklyPlanSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { createPlan, listPlans } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
async function handleGET(request: Request) { try { const user = await requireAuthenticatedUser(request); return NextResponse.json(await listPlans(user.userId)); } catch (error) { return problemResponse(error); } }
async function handlePOST(request: Request) { try { const user = await requireAuthenticatedUser(request); return NextResponse.json(await createPlan(user.userId, await parseJson(request, weeklyPlanSchema)), { status: 201 }); } catch (error) { return problemResponse(error); } }

export const GET = withRequestLogging('/v1/plans', handleGET);
export const POST = withRequestLogging('/v1/plans', handlePOST);
