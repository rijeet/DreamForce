import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { cancelAccountDeletion } from '@/src/application/account/account-deletion';
import { problemResponse, requireAuthenticatedUser } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handlePOST(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    await cancelAccountDeletion(user.userId);
    return new NextResponse(null, { status: 204 });
  } catch (error) {
    return problemResponse(error);
  }
}

export const POST = withRequestLogging('/v1/me/deletion/cancel', handlePOST);
