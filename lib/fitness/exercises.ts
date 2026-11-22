import data from "../../fitness/exercises.json";
import { MUSCLE_GROUP, type Exercise, type MuscleId } from "./figure";

/**
 * The exercise library. fitness/exercises.json is shared with the iPhone app
 * (bundled as a resource), so both draw identical movements.
 */
export const EXERCISES = data as unknown as Exercise[];

export function exerciseById(id: string): Exercise | undefined {
  return EXERCISES.find((e) => e.id === id);
}

export type Group = "Push" | "Pull" | "Legs" | "Core";
export const GROUPS: Group[] = ["Push", "Pull", "Legs", "Core"];

/** An exercise's group is the group of its first primary muscle. */
export function groupOf(ex: Exercise): Group {
  return MUSCLE_GROUP[ex.primary[0] as MuscleId];
}
