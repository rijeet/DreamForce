import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { refreshSessionSchema, sessionTokenResponseSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { rotateRefreshToken } from '../../../../src/application/auth/auth-service';
import { clientAddress, enforceRateLimits, parseJson, problemResponse } from '../../../../src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handlePOST(request: Request) {
  try {
    await enforceRateLimits([{ name: 'refresh-ip', subject: clientAddress(request), limit: 600, windowSeconds: 600 }]);
    const { refreshToken, nextRefreshToken } = await parseJson(request, refreshSessionSchema);
    return NextResponse.json(sessionTokenResponseSchema.parse(await rotateRefreshToken(refreshToken, nextRefreshToken)));
  } catch (error) {
    return problemResponse(error);
  }
}

export const POST = withRequestLogging('/v1/auth/refresh', handlePOST);
