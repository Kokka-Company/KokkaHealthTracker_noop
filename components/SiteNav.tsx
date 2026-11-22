import Link from "next/link";
import { cn } from "@/lib/cn";

/** Top-level navigation on the midnight header band. */
export function SiteNav({ active }: { active: "dashboard" | "fitness" }) {
  const item = (href: "/" | "/fitness", label: string, key: typeof active) => (
    <Link
      href={href}
      aria-current={active === key ? "page" : undefined}
      className={cn(
        "rounded-md px-3 py-1.5 text-xs font-semibold uppercase tracking-wider transition-colors",
        active === key
          ? "bg-brand-light/15 text-brand-light"
          : "text-brand-light/70 hover:bg-brand-light/10 hover:text-brand-light",
      )}
    >
      {label}
    </Link>
  );
  return (
    <nav className="flex items-center gap-1" aria-label="Main">
      {item("/", "Dashboard", "dashboard")}
      {item("/fitness", "Fitness", "fitness")}
    </nav>
  );
}
