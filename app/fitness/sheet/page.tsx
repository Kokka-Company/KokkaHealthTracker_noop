import { FigureFrame } from "@/components/fitness/ExerciseFigure";
import { EXERCISES } from "@/lib/fitness/exercises";

/**
 * Contact sheet for authoring: every exercise at five points in its loop.
 * Not linked from the UI; used to check poses at a glance.
 */
export const dynamic = "force-dynamic";

const PHASES = [0, 0.15, 0.3, 0.5, 0.75];

export default async function FigureSheet({ searchParams }: { searchParams: Promise<{ ids?: string; n?: string }> }) {
  const { ids, n } = await searchParams;
  // `?n=8` samples the loop evenly instead of the default five phases.
  const count = Number(n);
  const phases = count > 1 && count <= 12 ? Array.from({ length: count }, (_, i) => i / count) : PHASES;
  const only = ids?.split(",");
  const list = only ? EXERCISES.filter((e) => only.includes(e.id)) : EXERCISES;
  return (
    <div className="space-y-4 bg-white p-4">
      {list.map((ex) => (
        <div key={ex.id}>
          <p className="text-xs font-semibold text-gray-700">{ex.name}</p>
          <div className="grid gap-2" style={{ gridTemplateColumns: `repeat(${phases.length}, minmax(0, 1fr))` }}>
            {phases.map((p) => (
              <div key={p} className="aspect-square overflow-hidden rounded-lg">
                <FigureFrame exercise={ex} phase={p} />
              </div>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}
