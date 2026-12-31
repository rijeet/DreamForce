import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { adminSignInSchema, sessionTokenResponseSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { signInAdmin } from '../../../../../src/application/auth/auth-service';
import { clientAddress, enforceRateLimits, parseJson, problemResponse } from '../../../../../src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handlePOST(request: Request) {
  try {
    const input = await parseJson(request, adminSignInSchema);
    await enforceRateLimits([
      { name: 'admin-login-ip', subject: clientAddress(request), limit: 10, windowSeconds: 900 },
      { name: 'admin-login-email', subject: input.email.trim().toLowerCase(), limit: 20, windowSeconds: 900 },
    ]);
    return NextResponse.json(sessionTokenResponseSchema.parse(await signInAdmin(input.email, input.password)));
  } catch (error) {
    return problemResponse(error);
  }
}

export const POST = withRequestLogging('/v1/auth/admin/login', handlePOST);
