import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { dailyReviewSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { deleteDailyReview, getDailyReview, upsertDailyReview } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser, requireLocalDate } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
type Context = { params: Promise<{ localDate: string }> };
async function handleGET(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const localDate = requireLocalDate((await params).localDate); return NextResponse.json(await getDailyReview(user.userId, localDate)); } catch (error) { return problemResponse(error); } }
async function handlePUT(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const localDate = requireLocalDate((await params).localDate); return NextResponse.json(await upsertDailyReview(user.userId, localDate, await parseJson(request, dailyReviewSchema))); } catch (error) { return problemResponse(error); } }
async function handleDELETE(request: Request, { params }: Context) { try { const user = await requireAuthenticatedUser(request); const localDate = requireLocalDate((await params).localDate); await deleteDailyReview(user.userId, localDate); return new NextResponse(null, { status: 204 }); } catch (error) { return problemResponse(error); } }

export const GET = withRequestLogging('/v1/daily-reviews/[localDate]', handleGET);
export const PUT = withRequestLogging('/v1/daily-reviews/[localDate]', handlePUT);
export const DELETE = withRequestLogging('/v1/daily-reviews/[localDate]', handleDELETE);
