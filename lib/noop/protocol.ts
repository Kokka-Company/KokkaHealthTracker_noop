/**
 * Pure (database-free) half of the NOOP self-hosted push receiver.
 *
 * Implements the wire contract in docs/PUSH_PROTOCOL.md, protocol 1.0, for
 * the one stream this dashboard consumes: `dailyMetric` (replace_window,
 * keyed by `day`). Everything here is deterministic and covered by
 * tests/noop-protocol.test.ts.
 */

export const PROTOCOL_VERSION = "1.0";
export const SUPPORTED_VERSIONS = [PROTOCOL_VERSION] as const;

/** Streams this receiver advertises. The sender sends nothing else. */
export const ACCEPTED_STREAMS = ["dailyMetric"] as const;
export type AcceptedStream = (typeof ACCEPTED_STREAMS)[number];

export const MAX_RECORDS = 5000;
export const MAX_DECODED_BYTES = 4 * 1024 * 1024;
export const MAX_ENCODED_BYTES = MAX_DECODED_BYTES + 64 * 1024;
/** Widest replacement window accepted. The sender's horizon is 14 days. */
export const MAX_WINDOW_DAYS = 62;
const MAX_DEVICE_ID_LENGTH = 256;

/** Integer-valued dailyMetric members; every other member is a finite number. */
const DAILY_METRIC_INT_FIELDS = [
  "disturbances",
  "restingHr",
  "exerciseCount",
  "steps",
] as const;

export const DAILY_METRIC_FIELDS = [
  "totalSleepMin",
  "efficiency",
  "deepMin",
  "remMin",
  "lightMin",
  "disturbances",
  "restingHr",
  "avgHrv",
  "recovery",
  "strain",
  "exerciseCount",
  "spo2Pct",
  "skinTempDevC",
  "respRateBpm",
  "steps",
  "activeKcalEst",
  "spo2Red",
  "spo2Ir",
] as const;

export type DailyMetricField = (typeof DAILY_METRIC_FIELDS)[number];
export type DailyMetricData = Record<DailyMetricField, number | null>;
export type DailyMetricRecord = { day: string; data: DailyMetricData };

export type ReplaceWindow = {
  replacementId: string;
  selector: "day";
  startInclusive: string;
  endExclusive: string;
  part: number;
  parts: number;
};

export type BatchHeader = {
  protocolVersion: string;
  batchId: string;
  sourceId: string;
  deviceId: string;
  stream: AcceptedStream;
  delivery: "replace_window";
  recordCount: number;
  window: ReplaceWindow;
};

export type ParsedBatch = { header: BatchHeader; records: DailyMetricRecord[] };

export type Ack = {
  protocolVersion: string;
  batchId: string;
  stream: string;
  deviceId: string;
  endCursor: null;
  acceptedRows: number;
  status: "accepted";
};

/** A protocol failure with the HTTP status and machine-readable code to return. */
export class PushError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message?: string,
  ) {
    super(message ?? code);
  }
}

export function errorBody(code: string) {
  return { type: "error", protocolVersion: PROTOCOL_VERSION, code };
}

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const DAY_RE = /^(\d{4})-(\d{2})-(\d{2})$/;

export function isCanonicalUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value);
}

/** Strict YYYY-MM-DD that names a real calendar date. */
export function isDay(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const m = DAY_RE.exec(value);
  if (!m) return false;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const date = new Date(Date.UTC(y, mo - 1, d));
  return (
    date.getUTCFullYear() === y &&
    date.getUTCMonth() === mo - 1 &&
    date.getUTCDate() === d
  );
}

function daysBetween(start: string, end: string): number {
  return (Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / 86_400_000;
}

/**
 * Picks the protocol version from the sender's NOOP-Push-Accept-Version list:
 * the first entry, in the sender's order, that this receiver supports.
 */
export function negotiateVersion(header: string | null): string | null {
  if (!header) return null;
  for (const raw of header.split(",")) {
    const v = raw.trim();
    if ((SUPPORTED_VERSIONS as readonly string[]).includes(v)) return v;
  }
  return null;
}

export function capabilities(receiverStateId: string, version = PROTOCOL_VERSION) {
  return {
    type: "capabilities",
    protocolVersion: version,
    receiverStateId,
    streams: [...ACCEPTED_STREAMS],
  };
}

/** `Bearer <token>` → token, or null. */
export function bearerToken(header: string | null): string | null {
  if (!header) return null;
  const m = /^Bearer\s+(\S+)\s*$/i.exec(header);
  return m ? m[1] : null;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function parseLine(line: string, index: number): Record<string, unknown> {
  let value: unknown;
  try {
    value = JSON.parse(line);
  } catch {
    throw new PushError(400, "malformed_ndjson", `line ${index + 1} is not JSON`);
  }
  if (!isPlainObject(value)) {
    throw new PushError(400, "malformed_ndjson", `line ${index + 1} is not an object`);
  }
  return value;
}

function requireInt(value: unknown, min: number, max: number): value is number {
  return Number.isInteger(value) && (value as number) >= min && (value as number) <= max;
}

function parseHeader(obj: Record<string, unknown>): BatchHeader {
  if (obj.type !== "batch") throw new PushError(400, "malformed_header");
  if (obj.protocolVersion !== PROTOCOL_VERSION) {
    throw new PushError(422, "unsupported_version");
  }
  if (!isCanonicalUuid(obj.batchId)) throw new PushError(400, "invalid_batch_id");
  if (!isCanonicalUuid(obj.sourceId)) throw new PushError(400, "invalid_source_id");
  if (
    typeof obj.deviceId !== "string" ||
    obj.deviceId.length === 0 ||
    obj.deviceId.length > MAX_DEVICE_ID_LENGTH
  ) {
    throw new PushError(400, "invalid_device_id");
  }
  if (!(ACCEPTED_STREAMS as readonly unknown[]).includes(obj.stream)) {
    throw new PushError(422, "unsupported_stream");
  }
  if (obj.delivery !== "replace_window") throw new PushError(422, "invalid_delivery");
  if (!requireInt(obj.recordCount, 0, MAX_RECORDS)) {
    throw new PushError(400, "invalid_record_count");
  }
  if (obj.startCursor !== null || obj.endCursor !== null) {
    throw new PushError(400, "invalid_cursor");
  }

  const w = obj.window;
  if (!isPlainObject(w)) throw new PushError(400, "invalid_window");
  if (!isCanonicalUuid(w.replacementId)) throw new PushError(400, "invalid_window");
  if (w.selector !== "day") throw new PushError(422, "invalid_window");
  if (!isDay(w.startInclusive) || !isDay(w.endExclusive)) {
    throw new PushError(400, "invalid_window");
  }
  const width = daysBetween(w.startInclusive, w.endExclusive);
  if (width < 1 || width > MAX_WINDOW_DAYS) throw new PushError(422, "invalid_window");
  if (!requireInt(w.parts, 1, 10_000) || !requireInt(w.part, 1, w.parts as number)) {
    throw new PushError(400, "invalid_window");
  }
  // An empty authoritative window is exactly one zero-record part.
  if (obj.recordCount === 0 && w.parts !== 1) throw new PushError(400, "invalid_window");

  return {
    protocolVersion: obj.protocolVersion,
    batchId: obj.batchId,
    sourceId: obj.sourceId,
    deviceId: obj.deviceId,
    stream: obj.stream as AcceptedStream,
    delivery: "replace_window",
    recordCount: obj.recordCount as number,
    window: {
      replacementId: w.replacementId,
      selector: "day",
      startInclusive: w.startInclusive,
      endExclusive: w.endExclusive,
      part: w.part as number,
      parts: w.parts as number,
    },
  };
}

function parseDailyMetricRecord(
  obj: Record<string, unknown>,
  window: ReplaceWindow,
): DailyMetricRecord {
  if (obj.type !== "record") throw new PushError(400, "malformed_record");

  const key = obj.key;
  if (!isPlainObject(key) || Object.keys(key).length !== 1 || !isDay(key.day)) {
    throw new PushError(422, "invalid_record_key");
  }
  const day = key.day;
  if (day < window.startInclusive || day >= window.endExclusive) {
    throw new PushError(422, "record_outside_window");
  }

  const raw = obj.data;
  if (!isPlainObject(raw)) throw new PushError(422, "invalid_record_data");

  // Unknown members (a later minor version) are ignored, never interpreted.
  const data = {} as DailyMetricData;
  for (const field of DAILY_METRIC_FIELDS) {
    const value = raw[field];
    if (value === undefined || value === null) {
      data[field] = null;
      continue;
    }
    if (typeof value !== "number" || !Number.isFinite(value)) {
      throw new PushError(422, "invalid_record_data", `${field} is not a finite number`);
    }
    if (
      (DAILY_METRIC_INT_FIELDS as readonly string[]).includes(field) &&
      !Number.isInteger(value)
    ) {
      throw new PushError(422, "invalid_record_data", `${field} is not an integer`);
    }
    data[field] = value;
  }

  return { day, data };
}

/**
 * Parses and validates one decoded NDJSON entity. Throws PushError with the
 * status the receiver must return on any violation; never partially accepts.
 */
export function parseBatch(text: string): ParsedBatch {
  if (new TextEncoder().encode(text).byteLength > MAX_DECODED_BYTES) {
    throw new PushError(413, "entity_too_large");
  }
  if (text.charCodeAt(0) === 0xfeff) throw new PushError(400, "malformed_ndjson");
  // Every line, including the last, ends in LF; no blank lines.
  if (!text.endsWith("\n")) throw new PushError(400, "malformed_ndjson");
  const lines = text.slice(0, -1).split("\n");
  if (lines.some((l) => l.length === 0 || l.endsWith("\r"))) {
    throw new PushError(400, "malformed_ndjson");
  }

  const header = parseHeader(parseLine(lines[0], 0));
  if (lines.length - 1 !== header.recordCount) {
    throw new PushError(400, "record_count_mismatch");
  }

  const seen = new Set<string>();
  const records: DailyMetricRecord[] = [];
  for (let i = 1; i < lines.length; i++) {
    const record = parseDailyMetricRecord(parseLine(lines[i], i), header.window);
    if (seen.has(record.day)) throw new PushError(422, "duplicate_key");
    seen.add(record.day);
    records.push(record);
  }

  return { header, records };
}

export function ackFor(header: BatchHeader): Ack {
  return {
    protocolVersion: header.protocolVersion,
    batchId: header.batchId,
    stream: header.stream,
    deviceId: header.deviceId,
    endCursor: null,
    acceptedRows: header.recordCount,
    status: "accepted",
  };
}

export async function sha256Hex(bytes: Uint8Array | string): Promise<string> {
  const data = typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes;
  const digest = await crypto.subtle.digest("SHA-256", data as BufferSource);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * Reads the request entity, undoing `Content-Encoding: gzip`, and enforces
 * both the encoded and the decoded size bounds while streaming so a
 * compression bomb never lands in memory.
 */
export async function readEntity(
  body: ReadableStream<Uint8Array> | null,
  contentEncoding: string | null,
): Promise<Uint8Array> {
  const encoding = (contentEncoding ?? "identity").trim().toLowerCase();
  if (encoding !== "identity" && encoding !== "gzip") {
    throw new PushError(415, "unsupported_content_encoding");
  }
  if (!body) return new Uint8Array();

  let encodedBytes = 0;
  const counted = body.pipeThrough(
    new TransformStream<Uint8Array, Uint8Array>({
      transform(chunk, controller) {
        encodedBytes += chunk.byteLength;
        if (encodedBytes > MAX_ENCODED_BYTES) {
          controller.error(new PushError(413, "entity_too_large"));
          return;
        }
        controller.enqueue(chunk);
      },
    }),
  );

  const decoded =
    encoding === "gzip"
      ? counted.pipeThrough(new DecompressionStream("gzip") as unknown as TransformStream<Uint8Array, Uint8Array>)
      : counted;

  const chunks: Uint8Array[] = [];
  let total = 0;
  const reader = decoded.getReader();
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > MAX_DECODED_BYTES) {
        await reader.cancel();
        throw new PushError(413, "entity_too_large");
      }
      chunks.push(value);
    }
  } catch (error) {
    if (error instanceof PushError) throw error;
    throw new PushError(400, "malformed_entity");
  }

  const out = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.byteLength;
  }
  return out;
}

export function decodeUtf8(bytes: Uint8Array): string {
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    throw new PushError(400, "malformed_ndjson");
  }
}
