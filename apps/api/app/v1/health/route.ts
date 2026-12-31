import { withRequestLogging } from '@/src/interfaces/http/request-logging';
import { NextResponse } from "next/server";

export const runtime = "nodejs";

function handleGET() {
  return NextResponse.json({
    status: "ok",
    service: "dream-force-api",
  });
}

export const GET = withRequestLogging('/v1/health', handleGET);
