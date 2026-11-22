# Kokka Health dashboard ↔ iPhone app

The web dashboard at the repo root (`app/`, `lib/`, `components/`, `prisma/`) no longer talks to
WHOOP's cloud API. Its body data comes from the **Kokka Health iPhone app** (this repo's
`NOOPiOS` target), which reads the strap over Bluetooth, computes recovery / HRV / sleep / strain
on the phone, and pushes the results one way to the dashboard using NOOP's self-hosted push
protocol ([`PUSH_PROTOCOL.md`](PUSH_PROTOCOL.md), version 1.0).

```
WHOOP strap ──BLE──▶ iPhone app (computes dailyMetric) ──HTTPS push──▶ /api/noop/push ──▶ dashboard
                                                                       Microsoft Graph ──▶ calendar
```

## What is sent

Only the `dailyMetric` stream: one row per day with total sleep, efficiency, sleep stages,
disturbances, resting HR, HRV, recovery, strain, SpO2, skin-temperature deviation, respiratory
rate, steps and active calories. Raw heart-rate samples, sleep sessions, workouts and journal
entries are not sent. The phone sends a rolling 14-day window and only re-sends days that changed;
a day deleted on the phone is deleted on the dashboard on the next push.

The dashboard advertises `streams: ["dailyMetric"]` and the app sends nothing else.

## Receiver (dashboard side)

| File | Role |
|---|---|
| `app/api/noop/push/route.ts` | `GET` capabilities, `POST` one NDJSON batch → one acknowledgement |
| `app/api/noop/token/route.ts` | Generates (and revokes) the bearer token the phone uses |
| `lib/noop/protocol.ts` | Pure parsing/validation: framing, header, window, records, size limits, gzip |
| `lib/noop/receiver.ts` | Token auth, batch idempotency, replacement staging/supersession, atomic apply |
| `lib/noop/metrics.ts` | Reads today's pushed row for the dashboard and the outlook score |
| `components/PhoneSyncCard.tsx` | "Kokka Health iPhone app" card under Connections |

Database tables: `NoopPushToken` (SHA-256 of the token only), `NoopDailyMetric`, `NoopBatch`,
`NoopReplacement`, `NoopReplacementPart`. Writes for one request use the array form of
`prisma.$transaction`, which works on both SQLite and Cloudflare D1.

NOOP has no "sleep need" or "sleep performance", so the dashboard shows **sleep efficiency**
instead and the outlook's capacity comes from recovery alone.

Tests:

```bash
npm test                # unit tests, including tests/noop-protocol.test.ts
npm run test:receiver   # end-to-end through the route handlers on a throwaway SQLite file
```

## Pairing the phone

1. Open the dashboard → **Connections → Kokka Health iPhone app → Set up**. Copy the endpoint URL
   and the token. The token is shown once; **New token** revokes the old one.
2. On the iPhone: **More → Data → Kokka Dashboard sync**. Paste both values, turn sync on, tap
   **Test connection**, then **Export now**.
3. After that the app pushes automatically after each strap sync and when it is opened.

iPhone code: protocol logic in `Packages/WhoopStore/Sources/WhoopStore/SelfHostedPush/` (tested by
`swift test` in `Packages/WhoopStore`), app glue and the settings screen in
`StrandiOS/App/SelfHostedPush/`. Pushes are uncompressed. If iOS suspends the app mid-push, or the
network fails after the in-app retries (5 s, 30 s, 2 min), a background refresh task
(`<bundle id>.kokkapush`) is queued so iOS wakes the app to finish it, typically 15+ minutes later;
the next strap sync or app open also retries. A 401 or other configuration error does not queue a
retry: fix the URL or token in the app.

The phone only accepts `https://` endpoints, or plain `http://` to a private IP address
(for example `http://192.168.1.20:3000` on home Wi-Fi). `http://localhost` on the Mac is not
reachable from the phone, and `.local` hostnames are rejected by design.

## Before hosting it publicly

The dashboard's session model is single-user and has no login: the first visitor to connect
something becomes "the user", and `getOrCreateUser()` hands later visitors that same session. That
is fine on a laptop, but **on a public URL anyone could open the dashboard, see the health data,
or generate a new push token**. Put an access gate in front of everything except the phone's
endpoint before deploying. On Cloudflare that means a Cloudflare Access application on the
hostname, with a Bypass policy for the `/api/noop/push` path (the phone authenticates with its own
bearer token there).
