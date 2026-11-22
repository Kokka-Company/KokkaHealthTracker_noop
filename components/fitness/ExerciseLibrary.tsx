"use client";

import { useMemo, useState } from "react";
import { cn } from "@/lib/cn";
import {
  DISCIPLINES,
  DISCIPLINE_LABEL,
  MUSCLE_GROUP,
  MUSCLE_LABEL,
  type Discipline,
  type Exercise,
  type MuscleId,
} from "@/lib/fitness/figure";
import { ExerciseFigure } from "./ExerciseFigure";

type Group = "Push" | "Pull" | "Legs" | "Core";
const GROUPS: Group[] = ["Push", "Pull", "Legs", "Core"];

const groupOf = (ex: Exercise): Group => MUSCLE_GROUP[ex.primary[0]];

function Chip({ active, onClick, children }: { active: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={cn(
        "rounded-full border px-3 py-1 text-xs font-semibold tracking-wide transition-colors",
        active
          ? "border-brand-darker bg-brand-darker text-brand-light"
          : "border-gray-200 bg-white text-gray-600 hover:border-brand-mid hover:text-brand-darker",
      )}
    >
      {children}
    </button>
  );
}

function MuscleTag({ id, primary }: { id: MuscleId; primary: boolean }) {
  return (
    <span
      className={cn(
        "rounded px-1.5 py-0.5 text-[11px] font-medium",
        primary ? "bg-brand-darker text-brand-light" : "bg-gray-100 text-gray-600",
      )}
    >
      {MUSCLE_LABEL[id]}
    </span>
  );
}

export function ExerciseLibrary({ exercises }: { exercises: Exercise[] }) {
  const [discipline, setDiscipline] = useState<Discipline | null>(null);
  const [group, setGroup] = useState<Group | null>(null);
  const [muscle, setMuscle] = useState<MuscleId | null>(null);

  const inDiscipline = useMemo(
    () => exercises.filter((ex) => !discipline || ex.discipline === discipline),
    [exercises, discipline],
  );
  // Only offer areas, and muscles, that the current selection actually trains.
  const groups = GROUPS.filter((g) => inDiscipline.some((ex) => groupOf(ex) === g));
  const muscles = useMemo(() => {
    const set = new Set<MuscleId>();
    for (const ex of inDiscipline) {
      if (group && groupOf(ex) !== group) continue;
      ex.primary.forEach((m) => set.add(m));
    }
    return (Object.keys(MUSCLE_LABEL) as MuscleId[]).filter((m) => set.has(m));
  }, [inDiscipline, group]);

  const shown = inDiscipline.filter(
    (ex) =>
      (!group || groupOf(ex) === group) &&
      (!muscle || ex.primary.includes(muscle) || ex.secondary.includes(muscle)),
  );

  return (
    <div className="space-y-6">
      <div className="space-y-3">
        <div className="flex flex-wrap gap-2" role="group" aria-label="Discipline">
          <Chip active={discipline === null} onClick={() => { setDiscipline(null); setGroup(null); setMuscle(null); }}>
            All
          </Chip>
          {DISCIPLINES.map((d) => (
            <Chip key={d} active={discipline === d} onClick={() => { setDiscipline(d); setGroup(null); setMuscle(null); }}>
              {DISCIPLINE_LABEL[d]}
            </Chip>
          ))}
        </div>
        <div className="flex flex-wrap gap-2" role="group" aria-label="Muscle area">
          <Chip active={group === null} onClick={() => { setGroup(null); setMuscle(null); }}>
            All areas
          </Chip>
          {groups.map((g) => (
            <Chip key={g} active={group === g} onClick={() => { setGroup(g); setMuscle(null); }}>
              {g}
            </Chip>
          ))}
        </div>
        <div className="flex flex-wrap gap-1.5">
          {muscles.map((m) => (
            <button
              key={m}
              type="button"
              aria-pressed={muscle === m}
              onClick={() => setMuscle(muscle === m ? null : m)}
              className={cn(
                "rounded px-2 py-0.5 text-[11px] font-medium transition-colors",
                muscle === m ? "bg-brand-mid text-white" : "text-gray-500 hover:bg-gray-100 hover:text-brand-darker",
              )}
            >
              {MUSCLE_LABEL[m]}
            </button>
          ))}
        </div>
      </div>

      <p className="text-xs text-gray-500">
        {shown.length} of {exercises.length} exercises
        {muscle ? ` working the ${MUSCLE_LABEL[muscle].toLowerCase()}` : ""}
      </p>

      <ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {shown.map((ex) => (
          <li key={ex.id} className="overflow-hidden rounded-xl border border-gray-200 bg-white">
            <ExerciseFigure exercise={ex} className="aspect-square" />
            <div className="space-y-3 p-4">
              <div>
                <p className="eyebrow">{DISCIPLINE_LABEL[ex.discipline]} · {groupOf(ex)} · {ex.equipment}</p>
                <h3 className="mt-1 text-lg text-brand-darker font-display">{ex.name}</h3>
              </div>
              <div className="flex flex-wrap gap-1">
                {ex.primary.map((m) => <MuscleTag key={m} id={m} primary />)}
                {ex.secondary.map((m) => <MuscleTag key={m} id={m} primary={false} />)}
              </div>
              <ul className="space-y-1 text-xs leading-relaxed text-gray-600">
                {ex.cues.map((c) => (
                  <li key={c} className="flex gap-2">
                    <span className="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-brand-mid" aria-hidden />
                    {c}
                  </li>
                ))}
              </ul>
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}
