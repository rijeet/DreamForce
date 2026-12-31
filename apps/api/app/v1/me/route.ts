import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { updateMeSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { requestAccountDeletion } from '@/src/application/account/account-deletion';
import { getProfile, updateProfile, updateSettings } from '@/src/application/mvp/mvp-service';
import { parseJson, problemResponse, requireAuthenticatedUser } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
async function handleGET(request: Request) { try { const user = await requireAuthenticatedUser(request); return NextResponse.json(await getProfile(user.userId)); } catch (error) { return problemResponse(error); } }
async function handlePATCH(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    const { profile = {}, settings = {} } = await parseJson(request, updateMeSchema);
    if (Object.keys(profile).length) await updateProfile(user.userId, profile);
    if (Object.keys(settings).length) await updateSettings(user.userId, settings);
    return NextResponse.json(await getProfile(user.userId));
  } catch (error) {
    return problemResponse(error);
  }
}
async function handleDELETE(request: Request) { try { const user = await requireAuthenticatedUser(request); return NextResponse.json(await requestAccountDeletion(user.userId), { status: 202 }); } catch (error) { return problemResponse(error); } }

export const GET = withRequestLogging('/v1/me', handleGET);
export const PATCH = withRequestLogging('/v1/me', handlePATCH);
export const DELETE = withRequestLogging('/v1/me', handleDELETE);
