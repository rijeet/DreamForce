import { googleSignInSchema, sessionTokenResponseSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { exchangeGoogleAuthorizationCode, signInWithGoogleIdToken } from '../../../../src/application/auth/auth-service';
import { clientAddress, enforceRateLimits, parseJson, problemResponse } from '../../../../src/interfaces/http/auth';

export const runtime = 'nodejs';

export async function POST(request: Request) {
  try {
    // Generous, because mobile networks put many people behind one address.
    await enforceRateLimits([{ name: 'google-login-ip', subject: clientAddress(request), limit: 120, windowSeconds: 600 }]);
    const input = await parseJson(request, googleSignInSchema);
    const tokens = 'idToken' in input
      ? await signInWithGoogleIdToken(input.idToken, {
          timezone: input.timezone,
          termsAcceptedVersion: input.termsAcceptedVersion,
          screenTimeConsentVersion: input.screenTimeConsentVersion,
        })
      : await exchangeGoogleAuthorizationCode(input);
    return NextResponse.json(sessionTokenResponseSchema.parse(tokens), { status: 201 });
  } catch (error) {
    return problemResponse(error);
  }
}
