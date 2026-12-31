import { createSessionSchema } from '@dream-force/api-contract';
import { NextResponse } from 'next/server';

import { createFocusSession } from '@/src/application/mvp/mvp-service';
import { HttpProblem, parseJson, problemResponse, requireAuthenticatedUser } from '@/src/interfaces/http/auth';

export const runtime = 'nodejs';
export async function POST(request: Request) {
  try {
    const user = await requireAuthenticatedUser(request);
    const key = request.headers.get('idempotency-key');
    if (!key) throw new HttpProblem(400, 'IDEMPOTENCY_KEY_REQUIRED');
    if (key.length > 255) throw new HttpProblem(400, 'IDEMPOTENCY_KEY_INVALID');
    const input = await parseJson(request, createSessionSchema);
    return NextResponse.json(await createFocusSession(user.userId, input, key), { status: 201 });
  } catch (error) {
    return problemResponse(error);
  }
}
