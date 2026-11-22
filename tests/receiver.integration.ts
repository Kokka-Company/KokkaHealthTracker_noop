/**
 * End-to-end check of the NOOP push receiver against a real SQLite database,
 * through the actual route handlers. Run with:
 *
 *   npm run test:receiver
 *
 * which points DATABASE_URL at a throwaway file and `prisma db push`es it.
 */
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { gzipSync } from "node:zlib";
import { NextRequest } from "next/server";

import { prisma } from "../lib/db";
import { createPushToken } from "../lib/noop/receiver";
import { getBodyMetrics } from "../lib/noop/metrics";
import { GET, POST } from "../app/api/noop/push/route";

const URL = "http://localhost:3000/api/noop/push";
const SOURCE = randomUUID();
const DEVICE = "strap-A";
let userId = "";
let token = "";

before(async () => {
  await prisma.noopReplacementPart.deleteMany();
  await prisma.noopReplacement.deleteMany();
  await prisma.noopBatch.deleteMany();
  await prisma.noopDailyMetric.deleteMany();
  await prisma.noopPushToken.deleteMany();
  await prisma.user.deleteMany();
  const user = await prisma.user.create({ data: { timezone: "America/New_York" } });
  userId = user.id;
  token = await createPushToken(userId);
});

after(() => prisma.$disconnect());

type Win = { replacementId?: string; start?: string; end?: string; part?: number; parts?: number };

function body(records: [string, Record<string, number | null>][], w: Win = {}, batchId = randomUUID()) {
  const header = {
    type: "batch",
    protocolVersion: "1.0",
    batchId,
    sourceId: SOURCE,
    deviceId: DEVICE,
    stream: "dailyMetric",
    delivery: "replace_window",
    recordCount: records.length,
    startCursor: null,
    endCursor: null,
    window: {
      replacementId: w.replacementId ?? randomUUID(),
      selector: "day",
      startInclusive: w.start ?? "2026-11-02",
      endExclusive: w.end ?? "2026-11-16",
      part: w.part ?? 1,
      parts: w.parts ?? 1,
    },
  };
  const lines = [header, ...records.map(([day, data]) => ({ type: "record", key: { day }, data }))];
  return { text: lines.map((l) => JSON.stringify(l)).join("\n") + "\n", batchId };
}

async function post(text: string, opts: { gzip?: boolean; auth?: string } = {}) {
  const headers: Record<string, string> = {
    "content-type": "application/x-ndjson; charset=utf-8",
    authorization: opts.auth ?? `Bearer ${token}`,
  };
  let payload: BodyInit = text;
  if (opts.gzip) {
    headers["content-encoding"] = "gzip";
    payload = gzipSync(text) as unknown as BodyInit;
  }
  const res = await POST(new NextRequest(URL, { method: "POST", headers, body: payload }));
  return { status: res.status, json: await res.json() };
}

const days = async () =>
  (await prisma.noopDailyMetric.findMany({ where: { userId }, orderBy: { day: "asc" } })).map(
    (r) => r.day,
  );

test("capabilities: auth, version negotiation, document", async () => {
  const get = (h: Record<string, string>) => GET(new NextRequest(URL, { headers: h }));

  assert.equal((await get({ "noop-push-accept-version": "1.0" })).status, 401);
  assert.equal((await get({ authorization: "Bearer nope", "noop-push-accept-version": "1.0" })).status, 401);
  assert.equal((await get({ authorization: `Bearer ${token}`, "noop-push-accept-version": "2.0" })).status, 406);

  const res = await get({ authorization: `Bearer ${token}`, "noop-push-accept-version": "1.0" });
  assert.equal(res.status, 200);
  const doc = await res.json();
  assert.equal(doc.type, "capabilities");
  assert.equal(doc.protocolVersion, "1.0");
  assert.deepEqual(doc.streams, ["dailyMetric"]);
  assert.match(doc.receiverStateId, /^[0-9a-f-]{36}$/);
});

test("baseline, idempotent retry, conflict, and deletion by absence", async () => {
  const base = body([
    ["2026-11-14", { recovery: 70, restingHr: 52, avgHrv: 60, totalSleepMin: 420, efficiency: 0.91 }],
    ["2026-11-15", { recovery: 81.4, restingHr: 50, avgHrv: 66, totalSleepMin: 455, strain: 9.2 }],
  ]);
  const first = await post(base.text, { gzip: true });
  assert.equal(first.status, 200, JSON.stringify(first.json));
  assert.deepEqual(first.json, {
    protocolVersion: "1.0",
    batchId: base.batchId,
    stream: "dailyMetric",
    deviceId: DEVICE,
    endCursor: null,
    acceptedRows: 2,
    status: "accepted",
  });
  assert.deepEqual(await days(), ["2026-11-14", "2026-11-15"]);

  // Same batch, identity encoding this time: same ack, no new effects.
  const retry = await post(base.text);
  assert.equal(retry.status, 200);
  assert.deepEqual(retry.json, first.json);

  // Same batchId, different bytes: conflict, nothing changes.
  const conflicting = body([["2026-11-14", { recovery: 1 }]], {}, base.batchId);
  assert.equal((await post(conflicting.text)).status, 409);

  const m = await getBodyMetrics(userId, "2026-11-15");
  assert.equal(m.recoveryScore, 81);
  assert.equal(m.dayStrain, 9.2);
  assert.equal((await getBodyMetrics(userId, "2026-11-14")).sleepEfficiency, 91);

  // A new replacement without 11-14 deletes it (absence means delete).
  const next = await post(body([["2026-11-15", { recovery: 82 }]]).text);
  assert.equal(next.status, 200);
  assert.deepEqual(await days(), ["2026-11-15"]);
  assert.equal((await getBodyMetrics(userId, "2026-11-15")).recoveryScore, 82);

  // An empty authoritative window deletes everything inside it only.
  await post(body([["2026-10-01", { recovery: 50 }]], { start: "2026-10-01", end: "2026-10-02" }).text);
  const empty = await post(body([], { start: "2026-11-15", end: "2026-11-16" }).text);
  assert.equal(empty.status, 200);
  assert.equal(empty.json.acceptedRows, 0);
  assert.deepEqual(await days(), ["2026-10-01"]);
});

test("multi-part replacement applies only when complete; superseded parts get 409", async () => {
  const rid = randomUUID();
  const w = { replacementId: rid, start: "2026-11-02", end: "2026-11-16", parts: 2 };
  const p2 = await post(body([["2026-11-10", { recovery: 40 }]], { ...w, part: 2 }).text);
  assert.equal(p2.status, 200);
  assert.deepEqual(await days(), ["2026-10-01"], "staged part must not be visible yet");

  const p1 = await post(body([["2026-11-09", { recovery: 39 }]], { ...w, part: 1 }).text);
  assert.equal(p1.status, 200);
  assert.deepEqual(await days(), ["2026-10-01", "2026-11-09", "2026-11-10"]);

  // Start generation B, then generation C supersedes it before B completes.
  const b = randomUUID();
  const bw = { replacementId: b, parts: 2 };
  assert.equal((await post(body([["2026-11-09", { recovery: 1 }]], { ...bw, part: 1 }).text)).status, 200);
  assert.equal((await post(body([["2026-11-09", { recovery: 55 }]]).text)).status, 200);
  const late = await post(body([["2026-11-10", { recovery: 1 }]], { ...bw, part: 2 }).text);
  assert.equal(late.status, 409);
  assert.deepEqual(await days(), ["2026-10-01", "2026-11-09"]);
  assert.equal((await getBodyMetrics(userId, "2026-11-09")).recoveryScore, 55);
});

test("rejects bad media type and bad auth without writing", async () => {
  const res = await POST(
    new NextRequest(URL, {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: "{}",
    }),
  );
  assert.equal(res.status, 415);
  assert.equal((await res.json()).code, "unsupported_media_type");
  assert.equal((await post(body([]).text, { auth: "Bearer wrong" })).status, 401);
});
