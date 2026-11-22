"use client";

import { useState } from "react";
import { cn } from "@/lib/cn";

/**
 * Pairs the Kokka Health iPhone app with this dashboard: generates the push
 * token and shows it once, next to the endpoint URL, for the user to paste
 * into the app's "Kokka Dashboard sync" settings.
 */
export function PhoneSyncCard({
  linked,
  lastPushAt,
  timezone,
}: {
  linked: boolean;
  lastPushAt: Date | null;
  timezone: string;
}) {
  const [creds, setCreds] = useState<{
    token: string;
    endpoint: string;
    account?: { email: string | null; displayName: string | null };
  } | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function generate() {
    if (
      linked &&
      !window.confirm(
        "Generate a new token? The iPhone app will stop syncing until you paste the new one in.",
      )
    ) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const res = await fetch("/api/noop/token", { method: "POST" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      setCreds(await res.json());
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not create a token.");
    } finally {
      setBusy(false);
    }
  }

  const status = lastPushAt
    ? `Last push ${new Intl.DateTimeFormat("en-US", {
        timeZone: timezone,
        hour: "numeric",
        minute: "2-digit",
        month: "short",
        day: "numeric",
      }).format(new Date(lastPushAt))}`
    : linked
      ? "Token created. Waiting for the first push."
      : "Not set up";

  return (
    <div className="rounded-xl border border-gray-200 bg-white px-4 py-3">
      <div className="flex items-center gap-3">
        <span
          className={cn(
            "h-2 w-2 shrink-0 rounded-full",
            lastPushAt ? "bg-success" : linked ? "bg-gray-300" : "bg-caution",
          )}
          aria-hidden
        />
        <div className="min-w-0 flex-1">
          <p className="text-sm font-medium text-brand-darker">Kokka Health iPhone app</p>
          <p className="text-xs text-gray-500">{status}</p>
        </div>
        <button
          type="button"
          onClick={generate}
          disabled={busy}
          className={cn(
            "rounded-lg px-3 py-1.5 text-xs font-semibold transition-colors",
            linked
              ? "text-gray-500 hover:bg-gray-100 hover:text-brand-darker"
              : "bg-brand-mid text-white hover:bg-brand-dark",
          )}
        >
          {linked ? "New token" : "Set up"}
        </button>
      </div>

      {error && <p className="mt-2 text-xs text-error">{error}</p>}

      {creds && (
        <div className="mt-3 space-y-2 border-t border-gray-100 pt-3 text-xs text-gray-700">
          <p>
            In the iPhone app open <b>More → Data → Kokka Dashboard sync</b>, paste
            these values, turn sync on and tap <b>Test connection</b>. The
            token is shown only once.
          </p>
          <Field label="Endpoint URL" value={creds.endpoint} />
          {creds.account?.email && <Field label="Account email" value={creds.account.email} />}
          <Field label="Token" value={creds.token} />
        </div>
      )}
    </div>
  );
}

function Field({ label, value }: { label: string; value: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div>
      <p className="eyebrow">{label}</p>
      <div className="mt-1 flex items-center gap-2">
        <code className="min-w-0 flex-1 break-all rounded bg-gray-50 px-2 py-1 font-mono">
          {value}
        </code>
        <button
          type="button"
          onClick={async () => {
            await navigator.clipboard.writeText(value);
            setCopied(true);
            setTimeout(() => setCopied(false), 1500);
          }}
          className="rounded-lg px-2 py-1 font-medium text-gray-500 hover:bg-gray-100 hover:text-brand-darker"
        >
          {copied ? "Copied" : "Copy"}
        </button>
      </div>
    </div>
  );
}
