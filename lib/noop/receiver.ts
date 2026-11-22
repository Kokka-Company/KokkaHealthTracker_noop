import type { Prisma } from "@prisma/client";
import { prisma } from "../db";
import {
  PushError,
  ackFor,
  bearerToken,
  sha256Hex,
  type Ack,
  type DailyMetricRecord,
  type ParsedBatch,
} from "./protocol";

/**
 * Database half of the NOOP push receiver. Writes for one request are applied
 * with the array form of `prisma.$transaction`, so the same code runs on
 * SQLite locally and on Cloudflare D1 (which has no interactive transactions).
 */

/** Resolves the bearer token to its user, or throws 401. */
export async function authenticate(authorization: string | null) {
  const token = bearerToken(authorization);
  if (!token) throw new PushError(401, "unauthorized");

  const row = await prisma.noopPushToken.findUnique({
    where: { tokenSha256: await sha256Hex(token) },
    include: { user: true },
  });
  if (!row) throw new PushError(401, "unauthorized");

  // Best effort; never fail a push over bookkeeping.
  prisma.noopPushToken
    .update({ where: { id: row.id }, data: { lastUsedAt: new Date() } })
    .catch(() => undefined);

  return row.user;
}

/** Creates a new push token for the user. Returns the plaintext, once. */
export async function createPushToken(userId: string): Promise<string> {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const token = `kht_${Buffer.from(bytes).toString("base64url")}`;
  await prisma.noopPushToken.create({
    data: { userId, tokenSha256: await sha256Hex(token) },
  });
  return token;
}

export async function revokePushTokens(userId: string): Promise<void> {
  await prisma.noopPushToken.deleteMany({ where: { userId } });
}

function dailyMetricUpsert(
  userId: string,
  sourceId: string,
  deviceId: string,
  record: DailyMetricRecord,
): Prisma.PrismaPromise<unknown> {
  const data = { ...record.data, receivedAt: new Date() };
  return prisma.noopDailyMetric.upsert({
    where: {
      userId_sourceId_deviceId_day: { userId, sourceId, deviceId, day: record.day },
    },
    create: { userId, sourceId, deviceId, day: record.day, ...data },
    update: data,
  });
}

/**
 * Accepts one replace_window part. Returns the acknowledgement to send.
 *
 * - A repeated batchId with identical decoded bytes returns the stored ack.
 * - The first part of a new generation supersedes older incomplete ones.
 * - When the final part arrives, every staged record is upserted and rows in
 *   the window that the replacement does not contain are deleted, atomically.
 */
export async function acceptBatch(
  userId: string,
  batch: ParsedBatch,
  entitySha256: string,
): Promise<Ack> {
  const { header, records } = batch;
  const { sourceId, deviceId, stream, window } = header;
  const scope = { userId, sourceId, deviceId, stream };

  // --- Idempotency -----------------------------------------------------------
  const prior = await prisma.noopBatch.findUnique({
    where: {
      userId_sourceId_deviceId_batchId: {
        userId,
        sourceId,
        deviceId,
        batchId: header.batchId,
      },
    },
  });
  if (prior) {
    if (prior.entitySha256 !== entitySha256) throw new PushError(409, "batch_id_conflict");
    return JSON.parse(prior.ackJson) as Ack;
  }

  // --- Generation bookkeeping ---------------------------------------------------
  const generation = await prisma.noopReplacement.findUnique({
    where: {
      userId_sourceId_deviceId_stream_replacementId: {
        ...scope,
        replacementId: window.replacementId,
      },
    },
  });

  if (generation) {
    if (generation.status !== "staging") {
      // Superseded, or already applied: a part we have not seen cannot belong.
      throw new PushError(409, "replacement_closed");
    }
    if (
      generation.startInclusive !== window.startInclusive ||
      generation.endExclusive !== window.endExclusive ||
      generation.parts !== window.parts
    ) {
      throw new PushError(409, "replacement_conflict");
    }
  }

  const stagedParts = await prisma.noopReplacementPart.findMany({
    where: { ...scope, replacementId: window.replacementId },
  });
  if (stagedParts.some((p) => p.part === window.part)) {
    // Same part number under a different batchId.
    throw new PushError(409, "replacement_part_conflict");
  }

  const ack = ackFor(header);
  const writes: Prisma.PrismaPromise<unknown>[] = [];

  if (!generation) {
    // A new generation supersedes every older incomplete one in this scope.
    const older = await prisma.noopReplacement.findMany({
      where: { ...scope, status: "staging" },
      select: { replacementId: true },
    });
    const olderIds = older.map((g) => g.replacementId);
    if (olderIds.length > 0) {
      writes.push(
        prisma.noopReplacement.updateMany({
          where: { ...scope, replacementId: { in: olderIds } },
          data: { status: "superseded" },
        }),
        prisma.noopReplacementPart.deleteMany({
          where: { ...scope, replacementId: { in: olderIds } },
        }),
      );
    }
    writes.push(
      prisma.noopReplacement.create({
        data: {
          ...scope,
          replacementId: window.replacementId,
          selector: window.selector,
          startInclusive: window.startInclusive,
          endExclusive: window.endExclusive,
          parts: window.parts,
          status: "staging",
        },
      }),
    );
  }

  const complete = stagedParts.length + 1 === window.parts;

  if (complete) {
    const all: DailyMetricRecord[] = [
      ...stagedParts.flatMap((p) => JSON.parse(p.recordsJson) as DailyMetricRecord[]),
      ...records,
    ];
    const days = new Set<string>();
    for (const r of all) {
      if (days.has(r.day)) throw new PushError(422, "duplicate_key");
      days.add(r.day);
    }

    for (const r of all) writes.push(dailyMetricUpsert(userId, sourceId, deviceId, r));
    writes.push(
      prisma.noopDailyMetric.deleteMany({
        where: {
          userId,
          sourceId,
          deviceId,
          day: {
            gte: window.startInclusive,
            lt: window.endExclusive,
            notIn: [...days],
          },
        },
      }),
      prisma.noopReplacementPart.deleteMany({
        where: { ...scope, replacementId: window.replacementId },
      }),
      prisma.noopReplacement.update({
        where: {
          userId_sourceId_deviceId_stream_replacementId: {
            ...scope,
            replacementId: window.replacementId,
          },
        },
        data: { status: "applied" },
      }),
    );
  } else {
    writes.push(
      prisma.noopReplacementPart.create({
        data: {
          ...scope,
          replacementId: window.replacementId,
          part: window.part,
          batchId: header.batchId,
          recordsJson: JSON.stringify(records),
        },
      }),
    );
  }

  writes.push(
    prisma.noopBatch.create({
      data: {
        userId,
        sourceId,
        deviceId,
        batchId: header.batchId,
        entitySha256,
        ackJson: JSON.stringify(ack),
      },
    }),
  );

  await prisma.$transaction(writes);
  return ack;
}
