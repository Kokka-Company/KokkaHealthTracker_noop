import { NextResponse } from "next/server";
import { getOrCreateUser, getSessionUserId } from "@/lib/session";
import { createPushToken, revokePushTokens } from "@/lib/noop/receiver";
import { env } from "@/lib/env";

/**
 * Generates a push token for the iPhone app. Any previous token is revoked,
 * so there is only ever one live token. The plaintext is returned once and
 * never stored.
 */
export async function POST() {
  const user = await getOrCreateUser();
  await revokePushTokens(user.id);
  const token = await createPushToken(user.id);

  return NextResponse.json(
    {
      token,
      endpoint: `${env().APP_URL}/api/noop/push`,
      account: { email: user.email, displayName: user.displayName },
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}

/** Revokes the push token; the phone's next push gets 401. */
export async function DELETE() {
  const userId = await getSessionUserId();
  if (!userId) return NextResponse.json({ error: "Not signed in" }, { status: 401 });
  await revokePushTokens(userId);
  return NextResponse.json({ ok: true });
}
