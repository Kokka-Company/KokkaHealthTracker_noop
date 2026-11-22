import Image from "next/image";
import type { Metadata } from "next";

import { EXERCISES } from "@/lib/fitness/exercises";
import { ExerciseLibrary } from "@/components/fitness/ExerciseLibrary";
import { SiteNav } from "@/components/SiteNav";

export const metadata: Metadata = { title: "Fitness · Kokka Health" };

export default function FitnessPage() {
  return (
    <div className="flex min-h-screen flex-col">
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
            <SiteNav active="fitness" />
          </div>
          <div className="border-t border-brand-light/15 py-10 sm:py-12">
            <p className="eyebrow eyebrow-on-dark">Exercise library</p>
            <h1 className="mt-2 text-4xl text-brand-light font-display sm:text-5xl">Fitness</h1>
            <p className="mt-3 max-w-2xl text-sm leading-relaxed text-brand-light/70">
              Every movement loops continuously with the muscles it works lit up: bright for
              the main movers, softer for the helpers. Filter by discipline (gym, bodyweight, boxing, tennis), by area
              or by muscle. These
              exercises are the building blocks for the daily workout planner.
            </p>
          </div>
        </div>
      </header>

      <main className="flex-1 bg-gray-50">
        <div className="mx-auto w-full max-w-7xl px-4 py-10 sm:px-6 sm:py-12">
          <ExerciseLibrary exercises={EXERCISES} />
        </div>
      </main>

      <footer className="bg-brand-darker">
        <div className="mx-auto w-full max-w-7xl px-4 py-8 sm:px-6">
          <p className="text-xs text-brand-light/70">
            Animations are original Kokka figures drawn from fitness/exercises.json, shared
            with the iPhone app.
          </p>
        </div>
      </footer>
    </div>
  );
}
