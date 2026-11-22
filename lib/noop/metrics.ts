import { prisma } from "../db";
import type { MetricInputs } from "../scoring";

export type BodyMetrics = MetricInputs & {
  /** Sleep efficiency, 0–100. */
  sleepEfficiency: number | null;
  /** Blood oxygen, %. */
  spo2Pct: number | null;
  steps: number | null;
  /** Active calories, estimated on the phone. */
  activeKcal: number | null;
  /** When the phone last pushed this day's row. */
  receivedAt: Date | null;
};

export const EMPTY_BODY_METRICS: BodyMetrics = {
  recoveryScore: null,
  restingHeartRate: null,
  hrvMilli: null,
  sleepPerformance: null,
  sleepDurationMin: null,
  sleepNeedMin: null,
  respiratoryRate: null,
  dayStrain: null,
  sleepEfficiency: null,
  spo2Pct: null,
  steps: null,
  activeKcal: null,
  receivedAt: null,
};

const round = (v: number | null) => (v == null ? null : Math.round(v));

/**
 * Today's body metrics, as computed on the phone and pushed as `dailyMetric`.
 * If more than one strap or install reported the day, the most recently
 * pushed row wins.
 *
 * NOOP has no "sleep need" or "sleep performance", so those stay null and the
 * outlook's capacity is driven by recovery alone.
 */
export async function getBodyMetrics(userId: string, day: string): Promise<BodyMetrics> {
  const row = await prisma.noopDailyMetric.findFirst({
    where: { userId, day },
    orderBy: { receivedAt: "desc" },
  });
  if (!row) return EMPTY_BODY_METRICS;

  // NOOP stores efficiency as a 0–1 fraction; tolerate a percentage too.
  const efficiency =
    row.efficiency == null
      ? null
      : Math.round(row.efficiency <= 1 ? row.efficiency * 100 : row.efficiency);

  return {
    recoveryScore: round(row.recovery),
    restingHeartRate: row.restingHr,
    hrvMilli: row.avgHrv,
    sleepPerformance: null,
    sleepDurationMin: round(row.totalSleepMin),
    sleepNeedMin: null,
    respiratoryRate: row.respRateBpm,
    dayStrain: row.strain,
    sleepEfficiency: efficiency,
    spo2Pct: row.spo2Pct,
    steps: row.steps,
    activeKcal: round(row.activeKcalEst),
    receivedAt: row.receivedAt,
  };
}

/** Most recent push from any of the user's devices, or null. */
export async function lastPushAt(userId: string): Promise<Date | null> {
  const row = await prisma.noopDailyMetric.findFirst({
    where: { userId },
    orderBy: { receivedAt: "desc" },
    select: { receivedAt: true },
  });
  return row?.receivedAt ?? null;
}
