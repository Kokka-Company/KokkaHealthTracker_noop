import { NextResponse, type NextRequest } from "next/server";
import {
  PushError,
  capabilities,
  decodeUtf8,
  errorBody,
  negotiateVersion,
  parseBatch,
  readEntity,
  sha256Hex,
} from "@/lib/noop/protocol";
import { acceptBatch, authenticate } from "@/lib/noop/receiver";

/**
 * NOOP self-hosted push receiver — docs/PUSH_PROTOCOL.md, protocol 1.0.
 *
 *   GET  → capability document (which streams this receiver accepts)
 *   POST → one NDJSON batch, answered with one acknowledgement
 *
 * Authenticated by the bearer token generated on the dashboard. This route
 * must stay reachable by the phone even if the rest of the site sits behind
 * an access gate (see README → Hosting).
 */

export const dynamic = "force-dynamic";

function fail(error: unknown) {
  if (error instanceof PushError) {
    return NextResponse.json(errorBody(error.code), { status: error.status });
  }
  console.error("noop push: receiver failure", error);
  return NextResponse.json(errorBody("receiver_error"), { status: 500 });
}

export async function GET(request: NextRequest) {
  try {
    const user = await authenticate(request.headers.get("authorization"));
    const version = negotiateVersion(request.headers.get("noop-push-accept-version"));
    if (!version) throw new PushError(406, "unsupported_version");
    return NextResponse.json(capabilities(user.noopReceiverStateId, version));
  } catch (error) {
    return fail(error);
  }
}

export async function POST(request: NextRequest) {
  try {
    const user = await authenticate(request.headers.get("authorization"));

    const contentType = (request.headers.get("content-type") ?? "").toLowerCase();
    if (!contentType.startsWith("application/x-ndjson")) {
      throw new PushError(415, "unsupported_media_type");
    }

    const bytes = await readEntity(request.body, request.headers.get("content-encoding"));
    const batch = parseBatch(decodeUtf8(bytes));
    const ack = await acceptBatch(user.id, batch, await sha256Hex(bytes));

    return NextResponse.json(ack);
  } catch (error) {
    return fail(error);
  }
}
