import { prisma } from "./db";
import { getAccount } from "./tokens";
import { fetchCalendarDay } from "./calendar/microsoft";
import { computeOutlook } from "./scoring";
import type { CalendarDay } from "./calendar/types";
import { todayInZone, zonedDayStart, zonedDayEnd } from "./date";
import { getBodyMetrics } from "./noop/metrics";

export type SyncResult = {
  date: string;
  /** "ok" when the phone has pushed a dailyMetric row for this day. */
  body: "ok" | "missing";
  calendar: "ok" | "skipped" | "error";
  errors: string[];
};

/**
 * Pulls the day's calendar and writes one DailySnapshot row with the derived
 * outlook. Body metrics are not fetched — the iPhone app pushes them to
 * /api/noop/push — they are only read here to score the outlook.
 */
export async function syncDay(
  userId: string,
  date?: string,
): Promise<SyncResult> {
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
  const timezone = user.timezone || "UTC";
  const targetDate = date ?? todayInZone(timezone);

  const dayStart = zonedDayStart(targetDate, timezone);
  const dayEnd = zonedDayEnd(targetDate, timezone);

  const metrics = await getBodyMetrics(userId, targetDate);

  const result: SyncResult = {
    date: targetDate,
    body: metrics.receivedAt ? "ok" : "missing",
    calendar: "skipped",
    errors: [],
  };

  const snapshot: Record<string, unknown> = {};

  // --- Calendar ------------------------------------------------------------
  let calendarDay: CalendarDay | null = null;

  if (await getAccount(userId, "microsoft")) {
    try {
      calendarDay = await fetchCalendarDay(userId, dayStart, dayEnd, timezone);

      snapshot.calendarEventsJson = JSON.stringify(calendarDay);
      snapshot.meetingCount = calendarDay.meetingCount;
      snapshot.meetingMinutes = calendarDay.meetingMinutes;
      snapshot.firstEventAt = calendarDay.firstEventAt
        ? new Date(calendarDay.firstEventAt)
        : null;
      snapshot.lastEventAt = calendarDay.lastEventAt
        ? new Date(calendarDay.lastEventAt)
        : null;

      result.calendar = "ok";
    } catch (error) {
      result.calendar = "error";
      result.errors.push(
        error instanceof Error ? error.message : "Calendar sync failed.",
      );
    }
  }

  // --- Derived + persist ---------------------------------------------------
  // Nothing to record — don't overwrite a good snapshot with an empty one.
  if (result.body !== "ok" && result.calendar !== "ok") {
    return result;
  }

  const outlook = computeOutlook(metrics, calendarDay);
  snapshot.outlookScore = outlook.score;
  snapshot.outlookLabel = outlook.label;
  snapshot.syncedAt = new Date();

  await prisma.dailySnapshot.upsert({
    where: { userId_date: { userId, date: targetDate } },
    create: { userId, date: targetDate, ...snapshot },
    update: snapshot,
  });

  return result;
}
