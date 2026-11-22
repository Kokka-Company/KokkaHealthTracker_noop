import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";

import {
  MAX_DECODED_BYTES,
  PushError,
  ackFor,
  bearerToken,
  capabilities,
  isDay,
  negotiateVersion,
  parseBatch,
  readEntity,
} from "../lib/noop/protocol";

const BATCH_ID = "e835f32f-60e7-4c93-90a0-51eb6830119a";
const SOURCE_ID = "3a3486dd-5030-4e17-a00d-a781399890f9";
const REPLACEMENT_ID = "bf8b735e-f157-4a35-beb2-9b086d10d5bd";

function header(overrides: Record<string, unknown> = {}, window: Record<string, unknown> = {}) {
  return {
    type: "batch",
    protocolVersion: "1.0",
    batchId: BATCH_ID,
    sourceId: SOURCE_ID,
    deviceId: "strap-local-id",
    stream: "dailyMetric",
    delivery: "replace_window",
    recordCount: 2,
    startCursor: null,
    endCursor: null,
    window: {
      replacementId: REPLACEMENT_ID,
      selector: "day",
      startInclusive: "2026-11-02",
      endExclusive: "2026-11-16",
      part: 1,
      parts: 1,
      ...window,
    },
    ...overrides,
  };
}

const rec = (day: string, data: Record<string, unknown> = {}) => ({
  type: "record",
  key: { day },
  data: { recovery: 71.5, restingHr: 52, avgHrv: 64.2, totalSleepMin: 431, ...data },
});

const ndjson = (...objs: unknown[]) => objs.map((o) => JSON.stringify(o)).join("\n") + "\n";

function expectError(fn: () => unknown, status: number, code: string) {
  assert.throws(fn, (e: unknown) => {
    assert.ok(e instanceof PushError, `expected PushError, got ${e}`);
    assert.equal(e.status, status);
    assert.equal(e.code, code);
    return true;
  });
}

test("parses a valid dailyMetric replace_window batch", () => {
  const { header: h, records } = parseBatch(
    ndjson(header(), rec("2026-11-14"), rec("2026-11-15", { steps: 9000 })),
  );
  assert.equal(h.stream, "dailyMetric");
  assert.equal(records.length, 2);
  assert.equal(records[0].data.recovery, 71.5);
  assert.equal(records[1].data.steps, 9000);
  // Absent members are null, not undefined.
  assert.equal(records[0].data.spo2Pct, null);
});

test("an empty authoritative window is one zero-record part", () => {
  const { records } = parseBatch(ndjson(header({ recordCount: 0 })));
  assert.equal(records.length, 0);
  expectError(
    () => parseBatch(ndjson(header({ recordCount: 0 }, { parts: 2 }))),
    400,
    "invalid_window",
  );
});

test("ack echoes the header exactly", () => {
  const { header: h } = parseBatch(ndjson(header(), rec("2026-11-14"), rec("2026-11-15")));
  assert.deepEqual(ackFor(h), {
    protocolVersion: "1.0",
    batchId: BATCH_ID,
    stream: "dailyMetric",
    deviceId: "strap-local-id",
    endCursor: null,
    acceptedRows: 2,
    status: "accepted",
  });
});

test("framing violations are 400", () => {
  const ok = ndjson(header(), rec("2026-11-14"), rec("2026-11-15"));
  expectError(() => parseBatch(ok.slice(0, -1)), 400, "malformed_ndjson"); // no final LF
  expectError(() => parseBatch(ok + "\n"), 400, "malformed_ndjson"); // blank line
  expectError(() => parseBatch("﻿" + ok), 400, "malformed_ndjson"); // BOM
  expectError(() => parseBatch(ok.replace(/\n/g, "\r\n")), 400, "malformed_ndjson");
  expectError(() => parseBatch(ndjson(header(), rec("2026-11-14"))), 400, "record_count_mismatch");
});

test("header validation", () => {
  const one = (h: unknown) => () => parseBatch(ndjson(h, rec("2026-11-14"), rec("2026-11-15")));
  expectError(one(header({ protocolVersion: "2.0" })), 422, "unsupported_version");
  expectError(one(header({ stream: "hrSample" })), 422, "unsupported_stream");
  expectError(one(header({ delivery: "append" })), 422, "invalid_delivery");
  expectError(one(header({ batchId: BATCH_ID.toUpperCase() })), 400, "invalid_batch_id");
  expectError(one(header({ endCursor: { rowId: 1 } })), 400, "invalid_cursor");
  expectError(one(header({}, { selector: "startTs" })), 422, "invalid_window");
  expectError(one(header({}, { endExclusive: "2026-11-02" })), 422, "invalid_window");
  expectError(one(header({}, { part: 2, parts: 1 })), 400, "invalid_window");
  expectError(one(header({}, { startInclusive: "2026-02-30" })), 400, "invalid_window");
});

test("record validation", () => {
  const two = (a: unknown, b: unknown) => () => parseBatch(ndjson(header(), a, b));
  expectError(two(rec("2026-11-14"), rec("2026-11-14")), 422, "duplicate_key");
  expectError(two(rec("2026-11-14"), rec("2026-11-16")), 422, "record_outside_window");
  expectError(two(rec("2026-11-14"), rec("2026-11-01")), 422, "record_outside_window");
  expectError(two(rec("2026-11-14"), rec("2026-11-15", { restingHr: 52.5 })), 422, "invalid_record_data");
  expectError(two(rec("2026-11-14"), rec("2026-11-15", { recovery: "71" })), 422, "invalid_record_data");
  expectError(
    two(rec("2026-11-14"), { type: "record", key: { day: "2026-11-15", x: 1 }, data: {} }),
    422,
    "invalid_record_key",
  );
});

test("unknown data members are ignored, not stored", () => {
  const { records } = parseBatch(ndjson(header({ recordCount: 1 }), rec("2026-11-14", { future: 1 })));
  assert.equal("future" in records[0].data, false);
});

test("decoded size bound", () => {
  const big = "x".repeat(MAX_DECODED_BYTES + 1);
  expectError(() => parseBatch(big), 413, "entity_too_large");
});

test("readEntity: identity and gzip decode to the same bytes", async () => {
  const text = ndjson(header({ recordCount: 1 }), rec("2026-11-14"));
  const stream = (b: Uint8Array) => new Blob([b as BlobPart]).stream();
  const plain = await readEntity(stream(new TextEncoder().encode(text)), null);
  const gz = await readEntity(stream(gzipSync(text)), "gzip");
  assert.deepEqual(gz, plain);
  await assert.rejects(readEntity(stream(new Uint8Array([1])), "br"), (e: unknown) => {
    return e instanceof PushError && e.status === 415;
  });
});

test("readEntity: gzip bomb is cut off at the decoded bound", async () => {
  const bomb = gzipSync(Buffer.alloc(MAX_DECODED_BYTES + 1024, 0x61));
  await assert.rejects(readEntity(new Blob([bomb]).stream(), "gzip"), (e: unknown) => {
    return e instanceof PushError && e.status === 413;
  });
});

test("capability negotiation and document", () => {
  assert.equal(negotiateVersion("1.0"), "1.0");
  assert.equal(negotiateVersion("1.1, 1.0"), "1.0");
  assert.equal(negotiateVersion("2.0"), null);
  assert.equal(negotiateVersion(null), null);
  assert.deepEqual(capabilities("5fc7b9a0-8055-4e49-a308-3a290f98d81a"), {
    type: "capabilities",
    protocolVersion: "1.0",
    receiverStateId: "5fc7b9a0-8055-4e49-a308-3a290f98d81a",
    streams: ["dailyMetric"],
  });
});

test("helpers", () => {
  assert.equal(bearerToken("Bearer abc"), "abc");
  assert.equal(bearerToken("bearer abc "), "abc");
  assert.equal(bearerToken("Basic abc"), null);
  assert.equal(isDay("2024-02-29"), true);
  assert.equal(isDay("2026-02-29"), false);
});
