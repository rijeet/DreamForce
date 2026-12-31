import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { logoutSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { revokeRefreshToken } from '../../../../src/application/auth/auth-service';
import { parseJson, problemResponse } from '../../../../src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handlePOST(request: Request) {
  try {
    const { refreshToken } = await parseJson(request, logoutSchema);
    await revokeRefreshToken(refreshToken);
    return new NextResponse(null, { status: 204 });
  } catch (error) {
    return problemResponse(error);
  }
}

export const POST = withRequestLogging('/v1/auth/logout', handlePOST);
