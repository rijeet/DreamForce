import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from 'next/server';

import { problemResponse, requireAdmin } from '../../../../src/interfaces/http/auth';

export const runtime = 'nodejs';

async function handleGET(request: Request) {
  try {
    const admin = await requireAdmin(request);
    return NextResponse.json({ status: 'ok', role: admin.role });
  } catch (error) {
    return problemResponse(error);
  }
}

export const GET = withRequestLogging('/v1/admin/health', handleGET);
