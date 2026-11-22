import Image from "next/image";
import Link from "next/link";

import { getCurrentUser } from "@/lib/session";
import { prisma } from "@/lib/db";
import { microsoftConfigured } from "@/lib/env";
import { EMPTY_BODY_METRICS, getBodyMetrics, lastPushAt } from "@/lib/noop/metrics";
import { computeOutlook } from "@/lib/scoring";
import { todayInZone, formatDayLabel, formatDuration } from "@/lib/date";
import type { CalendarDay } from "@/lib/calendar/types";

import { OutlookHeader } from "@/components/OutlookHeader";
import { MetricCard, type MetricTone } from "@/components/MetricCard";
import { InsightList } from "@/components/InsightList";
import { CalendarTimeline } from "@/components/CalendarTimeline";
import { ConnectionBar } from "@/components/ConnectionBar";
import { PhoneSyncCard } from "@/components/PhoneSyncCard";
import { SiteNav } from "@/components/SiteNav";

// Always render fresh — the dashboard reflects mutable per-request state.
export const dynamic = "force-dynamic";

function recoveryTone(score: number | null): MetricTone {
  if (score === null) return "neutral";
  if (score >= 67) return "good";
  if (score >= 34) return "warn";
  return "bad";
}

function Banner({ message, ok }: { message: string; ok: boolean }) {
  return (
    <div
      role="status"
      className={
        ok
          ? "rounded-xl border border-success/30 bg-success-bg px-4 py-3 text-sm text-gray-700"
          : "rounded-xl border border-error/40 bg-error/5 px-4 py-3 text-sm text-gray-700"
      }
    >
      {message}
    </div>
  );
}

/** Section heading in the light sections: eyebrow over a Playfair title. */
function SectionHeading({ eyebrow, title }: { eyebrow: string; title: string }) {
  return (
    <div className="mb-4">
      <p className="eyebrow">{eyebrow}</p>
      <h2 className="mt-1.5 text-xl text-brand-darker font-display">{title}</h2>
    </div>
  );
}

export default async function DashboardPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const errorMessage =
    typeof params.error === "string" ? params.error : undefined;
  const successMessage =
    typeof params.connected === "string" ? params.connected : undefined;

  const user = await getCurrentUser();
  const timezone = user?.timezone || "UTC";
  const today = todayInZone(timezone);

  const snapshot = user
    ? await prisma.dailySnapshot.findUnique({
        where: { userId_date: { userId: user.id, date: today } },
      })
    : null;

  const connectedProviders = new Set(user?.accounts.map((a) => a.provider) ?? []);

  // Body metrics come straight from the phone's latest push for today.
  const metrics = user ? await getBodyMetrics(user.id, today) : EMPTY_BODY_METRICS;
  const phoneLastPush = user ? await lastPushAt(user.id) : null;
  const phoneLinked = Boolean(
    user && (await prisma.noopPushToken.count({ where: { userId: user.id } })) > 0,
  );

  // "Fresh" = the phone has pushed within the last six hours.
  const phoneFresh =
    phoneLastPush != null && Date.now() - phoneLastPush.getTime() < 6 * 60 * 60 * 1000;

  let calendarDay: CalendarDay | null = null;
  if (snapshot?.calendarEventsJson) {
    try {
      calendarDay = JSON.parse(snapshot.calendarEventsJson) as CalendarDay;
    } catch {
      calendarDay = null;
    }
  }

  const outlook = computeOutlook(metrics, calendarDay);

  return (
    <div className="flex min-h-screen flex-col">
      {/*
       * Dark section. The brand alternates full-bleed brand-darker against
       * light down the page — that rhythm is the layout system, and it is why
       * this tool has no theme toggle.
       */}
      <header className="bg-brand-darker">
        <div className="mx-auto w-full max-w-7xl px-4 sm:px-6">
          <div className="flex items-center justify-between gap-4 py-5">
            <Image
              src="/brand/lockup-horizontal-blue.svg"
              alt="Kokka &amp; Company"
              width={200}
              height={31}
              priority
              className="h-[26px] w-auto sm:h-[30px]"
            />
            <SiteNav active="dashboard" />
            <div className="hidden items-center gap-4 sm:flex">
              <a
                href="#connections"
                className="flex items-center gap-2 rounded-full border border-brand-light/25 px-3 py-1.5 text-xs font-medium text-brand-light hover:bg-brand-light/10"
              >
                <span
                  aria-hidden
                  className={phoneFresh ? "h-2 w-2 rounded-full bg-success" : "h-2 w-2 rounded-full bg-brand-light/40"}
                />
                {phoneFresh ? "Phone synced" : phoneLinked ? "Phone not synced today" : "Phone not linked"}
              </a>
              <div className="text-right">
                <p className="text-sm font-medium text-brand-light">
                  {user?.email ?? user?.displayName ?? "Not signed in"}
                </p>
                <p className="text-xs text-brand-light/70">{timezone}</p>
              </div>
            </div>
          </div>

          <div className="border-t border-brand-light/15 py-10 sm:py-14">
            <OutlookHeader
              outlook={outlook}
              dayLabel={formatDayLabel(today, timezone)}
            />
          </div>
        </div>
      </header>

      {/* Light section. */}
      <main className="flex-1 bg-gray-50">
        <div className="mx-auto w-full max-w-7xl space-y-10 px-4 py-10 sm:px-6 sm:py-14">
          {(errorMessage || successMessage) && (
            <div className="space-y-3">
              {errorMessage && <Banner message={errorMessage} ok={false} />}
              {successMessage && <Banner message={successMessage} ok />}
            </div>
          )}

          <section>
            <SectionHeading eyebrow="Today" title="Body" />
            <div className="grid gap-3 sm:grid-cols-3">
              <MetricCard
                size="lg"
                label="Battery"
                value={metrics.recoveryScore}
                unit="%"
                tone={recoveryTone(metrics.recoveryScore ?? null)}
                detail="How charged you are, from overnight HRV, resting HR and sleep."
              />
              <MetricCard
                size="lg"
                label="Sleep"
                value={
                  metrics.sleepDurationMin != null
                    ? formatDuration(metrics.sleepDurationMin)
                    : null
                }
                detail={
                  metrics.sleepEfficiency != null
                    ? `${metrics.sleepEfficiency}% efficient`
                    : "Time asleep last night."
                }
              />
              <MetricCard
                size="lg"
                label="Effort"
                value={metrics.dayStrain != null ? metrics.dayStrain.toFixed(1) : null}
                detail="Cardiovascular load so far today, 0–21."
              />
            </div>

            <Link
              href="/fitness"
              className="mt-3 flex items-center justify-between gap-4 rounded-xl border border-gray-200 bg-white p-4 transition-colors hover:border-brand-mid/40"
            >
              <div>
                <p className="eyebrow">Workout plan</p>
                <p className="mt-1.5 text-sm text-gray-700">
                  The daily planner is coming. Browse the exercise library for now.
                </p>
              </div>
              <span aria-hidden className="text-brand-mid">→</span>
            </Link>

            <div className="mt-3 grid grid-cols-2 gap-3 lg:grid-cols-5">
              <MetricCard
                label="HRV"
                value={metrics.hrvMilli != null ? Math.round(metrics.hrvMilli) : null}
                unit="ms"
                detail="Overnight heart rate variability."
              />
              <MetricCard
                label="Blood oxygen"
                value={metrics.spo2Pct != null ? Math.round(metrics.spo2Pct) : null}
                unit="%"
                detail="Overnight average."
              />
              <MetricCard
                label="Resting HR"
                value={metrics.restingHeartRate}
                unit="bpm"
                detail="Lower generally means better recovered."
              />
              <MetricCard
                label="Steps"
                value={metrics.steps != null ? metrics.steps.toLocaleString("en-US") : null}
                detail="So far today."
              />
              <MetricCard
                label="Calories"
                value={metrics.activeKcal != null ? metrics.activeKcal.toLocaleString("en-US") : null}
                unit="kcal"
                detail="Active calories, estimated."
              />
            </div>
          </section>

          <div className="grid gap-10 lg:grid-cols-5 lg:gap-8">
            <section className="lg:col-span-3">
              <SectionHeading eyebrow="Read-out" title="What this means today" />
              <InsightList insights={outlook.insights} />
            </section>

            <section className="lg:col-span-2">
              <SectionHeading eyebrow="Calendar" title="Today's schedule" />
              <CalendarTimeline day={calendarDay} timezone={timezone} />
            </section>
          </div>

          <section id="connections" className="border-t border-gray-200 pt-8">
            <SectionHeading eyebrow="Sources" title="Connections" />
            <div className="mb-3">
              <PhoneSyncCard linked={phoneLinked} lastPushAt={phoneLastPush} timezone={timezone} />
            </div>
            <ConnectionBar
              timezone={timezone}
              lastSyncedAt={snapshot?.syncedAt ?? null}
              canSync={phoneLinked}
              connections={[
                {
                  provider: "microsoft",
                  name: "Microsoft 365 Calendar",
                  connected: connectedProviders.has("microsoft"),
                  configured: microsoftConfigured(),
                },
              ]}
            />
          </section>
        </div>
      </main>

      {/* Closing dark section, completing the alternation. */}
      <footer className="bg-brand-darker">
        <div className="mx-auto flex w-full max-w-7xl flex-wrap items-center justify-between gap-4 px-4 py-8 sm:px-6">
          <div className="flex items-center gap-3">
            <Image
              src="/brand/k-mark-blue.svg"
              alt=""
              width={24}
              height={24}
              className="h-6 w-auto opacity-80"
            />
            <p className="text-xs text-brand-light/70">
              Kokka &amp; Company — self-hosted. Your data stays on your machine.
            </p>
          </div>
          <p className="text-xs text-brand-light/70">
            Body data is pushed from the Kokka Health iPhone app; demand comes
            from Microsoft Graph.
          </p>
        </div>
      </footer>
    </div>
  );
}
