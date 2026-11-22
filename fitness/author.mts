// Source of truth for the exercise library: `npm run fitness:build` writes fitness/exercises.json.
// IK targets are derived from the engine's own FK, so planted hands/feet sit exactly where the pose puts them.
import { writeFileSync } from "node:fs";
import { anchorJoints, solve, twoBone, type Discipline, type Exercise, type Pose, type Limb, type Prop } from "../lib/fitness/figure";

const OUT = new URL("./exercises.json", import.meta.url);
const L = (upper: number, lower: number, end: number): Limb => ({ upper, lower, end });
const STAND = L(0, 0, 90);
const HANG = L(0, 0, 0);
const r1 = (n: number) => Math.round(n * 10) / 10;

function world(ex: Pick<Exercise, "anchor" | "anchorAt">, pose: Pose) {
  return anchorJoints(solve(pose), ex.anchor, ex.anchorAt);
}

/** Gym entries omit `discipline` (it defaults to "gym" on output); every other entry states it. */
type Def = Omit<Exercise, "discipline"> & { discipline?: Discipline };
const E: Def[] = [];

// ---------------- LEGS ----------------
E.push({
  id: "back-squat", name: "Back squat", equipment: "Barbell, squat rack",
  primary: ["quads", "glutes"], secondary: ["hamstrings", "lowerBack", "abs"],
  tempo: 3.2, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "barbell", at: "upperBack" }],
  cues: ["Brace before you descend", "Knees track over toes", "Drive up through the whole foot"],
  frames: [
    { at: 0, pose: { torso: 8, armNear: L(-48, 150, 150), legNear: STAND } },
    { at: 0.5, pose: { torso: 44, armNear: L(-8, 188, 188), legNear: L(86, -34, 90) } },
  ],
});
E.push({
  id: "goblet-squat", name: "Goblet squat", equipment: "Dumbbell or kettlebell",
  primary: ["quads", "glutes"], secondary: ["abs", "hamstrings"],
  tempo: 3.0, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "dumbbell", at: "handNear" }],
  cues: ["Hold the weight against your chest", "Sit between your heels", "Chest stays tall"],
  frames: [
    { at: 0, pose: { torso: 3, armNear: L(18, 168, 168), legNear: STAND } },
    { at: 0.5, pose: { torso: 26, armNear: L(40, 190, 190), legNear: L(94, -38, 90) } },
  ],
});
E.push({
  id: "romanian-deadlift", name: "Romanian deadlift", equipment: "Barbell",
  primary: ["hamstrings", "glutes"], secondary: ["lowerBack", "forearms"],
  tempo: 3.4, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "barbell", at: "handNear" }],
  cues: ["Soft knees, hips push back", "Bar slides down the thighs", "Stop when the hamstrings are loaded"],
  frames: [
    { at: 0, pose: { torso: 0, armNear: HANG, legNear: STAND } },
    { at: 0.5, pose: { torso: 72, armNear: L(-2, -2, -2), legNear: L(16, -6, 90) } },
  ],
});
{
  const base = { anchor: "ankleNear" as const, anchorAt: { x: 22, y: 180 } };
  E.push({
    id: "split-squat", name: "Split squat", equipment: "Dumbbells",
    primary: ["quads", "glutes"], secondary: ["hamstrings", "calves"],
    tempo: 3.0, ...base,
    props: [{ kind: "dumbbell", at: "handNear" }],
    cues: ["Long stance, torso upright", "Back knee drops straight down", "Front heel stays planted"],
    frames: [
      { at: 0, pose: { torso: 2, armNear: HANG, legNear: L(22, -6, 90), legFar: L(-30, -30, 60) } },
      { at: 0.5, pose: { torso: 2, armNear: HANG, legNear: L(80, -8, 90), legFar: L(-10, -80, 60) } },
    ],
    ik: [{ limb: "legFar", target: { x: -36, y: 171 }, bend: 1, end: 58 }],
  });
}
E.push({
  id: "glute-bridge", discipline: "bodyweight", name: "Glute bridge", equipment: "Bodyweight",
  primary: ["glutes"], secondary: ["hamstrings", "lowerBack"],
  tempo: 2.8, anchor: "ankleNear", anchorAt: { x: 38, y: 180 },
  viewBox: [-100, 40, 200, 155],
  cues: ["Feet flat, hip-width", "Drive through the heels", "Squeeze at the top, ribs down"],
  frames: [
    { at: 0, pose: { torso: -88, head: 8, armNear: L(92, 92, 92), legNear: L(132, -18, 90) } },
    { at: 0.5, pose: { torso: -117, head: 30, armNear: L(76, 92, 92), legNear: L(104, -26, 90) } },
  ],
});
E.push({
  id: "calf-raise", name: "Standing calf raise", equipment: "Bodyweight or dumbbells",
  primary: ["calves"], secondary: [],
  tempo: 2.2, anchor: "toeNear", anchorAt: { x: 10, y: 180 },
  props: [{ kind: "dumbbell", at: "handNear" }],
  cues: ["Rise as high as you can", "Pause at the top", "Lower slowly past level"],
  frames: [
    { at: 0, pose: { torso: 0, armNear: HANG, legNear: L(0, 0, 90) } },
    { at: 0.5, pose: { torso: 0, armNear: HANG, legNear: L(0, 0, 52) } },
  ],
});
E.push({
  id: "kettlebell-swing", name: "Kettlebell swing", equipment: "Kettlebell",
  primary: ["glutes", "hamstrings"], secondary: ["lowerBack", "abs", "frontDelts"],
  tempo: 1.7, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "kettlebell", at: "handNear" }],
  cues: ["Hinge, don't squat", "Snap the hips forward", "Arms are ropes — the hips do the work"],
  frames: [
    { at: 0, pose: { torso: 68, armNear: L(-28, -28, -28), legNear: L(30, -12, 90) } },
    { at: 0.5, pose: { torso: -4, armNear: L(88, 88, 88), legNear: STAND } },
  ],
});

// ---------------- PUSH ----------------
E.push({
  id: "bench-press", name: "Bench press", equipment: "Barbell, flat bench",
  primary: ["chest", "triceps"], secondary: ["frontDelts"],
  tempo: 3.0, anchor: "pelvis", anchorAt: { x: 15, y: 124 },
  viewBox: [-95, 20, 200, 175],
  props: [{ kind: "bench", x: -62, y: 136, w: 92, h: 8 }, { kind: "barbell", at: "wristNear" }],
  cues: ["Shoulder blades pinned back", "Lower to the sternum", "Press up and slightly back"],
  frames: [
    { at: 0, pose: { torso: -90, armNear: L(178, 180, 180), legNear: L(68, 0, 90) } },
    { at: 0.5, pose: { torso: -90, armNear: L(72, 166, 166), legNear: L(68, 0, 90) } },
  ],
});
{
  const ex = { anchor: "toeNear" as const, anchorAt: { x: -64, y: 180 } };
  const top: Pose = { torso: 70.5, armNear: HANG, legNear: L(-70.5, -70.5, 19.5) };
  const shoulder = world(ex, top).shoulder;
  const hand = { x: r1(shoulder.x + 2), y: 177 };
  E.push({
    id: "push-up", discipline: "bodyweight", name: "Push-up", equipment: "Bodyweight",
    primary: ["chest", "triceps"], secondary: ["frontDelts", "abs"],
    tempo: 2.6, ...ex, viewBox: [-100, 30, 200, 160],
    cues: ["Hands under shoulders", "Body in one straight line", "Chest to a fist's height off the floor"],
    frames: [
      { at: 0, pose: top },
      { at: 0.5, pose: { torso: 81, armNear: HANG, legNear: L(-81, -81, 9) } },
    ],
    ik: [
      { limb: "armNear", target: hand, bend: -1, end: 90 },
      { limb: "armFar", target: { x: hand.x - 3, y: hand.y }, bend: -1, end: 90 },
    ],
  });
}
E.push({
  id: "overhead-press", name: "Overhead press", equipment: "Barbell",
  primary: ["frontDelts", "triceps"], secondary: ["traps", "abs"],
  tempo: 3.0, anchor: "ankleNear", anchorAt: { x: 0, y: 180 },
  props: [{ kind: "barbell", at: "wristNear" }],
  cues: ["Squeeze glutes, brace", "Move your head back, then through", "Lock out over mid-foot"],
  frames: [
    { at: 0, pose: { torso: -2, armNear: L(32, 172, 172), legNear: STAND } },
    { at: 0.5, pose: { torso: -4, armNear: L(176, 178, 178), legNear: STAND } },
  ],
});
E.push({
  id: "triceps-pushdown", name: "Triceps pushdown", equipment: "Cable, rope or bar",
  primary: ["triceps"], secondary: ["forearms"],
  tempo: 2.4, anchor: "ankleNear", anchorAt: { x: -10, y: 180 },
  props: [{ kind: "cable", from: { x: 32, y: -2 }, to: "handNear" }],
  cues: ["Elbows locked at your sides", "Push to full extension", "Control the return"],
  frames: [
    { at: 0, pose: { torso: 10, armNear: L(6, 140, 140), legNear: STAND } },
    { at: 0.5, pose: { torso: 10, armNear: L(6, 8, 8), legNear: STAND } },
  ],
});

// ---------------- PULL ----------------
E.push({
  id: "deadlift", name: "Deadlift", equipment: "Barbell",
  primary: ["glutes", "hamstrings", "lowerBack"], secondary: ["quads", "traps", "forearms", "lats"],
  tempo: 3.6, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "barbell", at: "handNear" }],
  cues: ["Bar over mid-foot", "Flat back, chest up", "Push the floor away, finish with the glutes"],
  frames: [
    { at: 0, pose: { torso: 56, armNear: L(-3, -3, -3), legNear: L(56, -22, 90) } },
    { at: 0.5, pose: { torso: 0, armNear: HANG, legNear: STAND } },
  ],
});
E.push({
  id: "pull-up", name: "Pull-up", equipment: "Pull-up bar",
  primary: ["lats", "biceps"], secondary: ["rearDelts", "forearms", "traps"],
  tempo: 3.0, anchor: "handNear", anchorAt: { x: 4, y: -14 },
  viewBox: [-112, -50, 224, 238],
  props: [{ kind: "bar", x: 4, y: -14 }],
  cues: ["Start from a dead hang", "Drive elbows down to your ribs", "Chin clears the bar"],
  frames: [
    { at: 0, pose: { torso: -4, armNear: L(178, 178, 178), legNear: L(16, -58, 34) } },
    { at: 0.5, pose: { torso: -12, armNear: L(18, 172, 172), legNear: L(22, -52, 40) } },
  ],
});
E.push({
  id: "barbell-row", name: "Bent-over row", equipment: "Barbell",
  primary: ["lats", "rearDelts"], secondary: ["biceps", "traps", "lowerBack"],
  tempo: 2.8, anchor: "ankleNear", anchorAt: { x: -5, y: 180 },
  props: [{ kind: "barbell", at: "handNear" }],
  cues: ["Hinge to ~45°, back flat", "Pull the bar to your lower ribs", "Lower without losing position"],
  frames: [
    { at: 0, pose: { torso: 62, armNear: L(-2, -2, -2), legNear: L(26, -8, 90) } },
    { at: 0.5, pose: { torso: 60, armNear: L(-78, 4, 4), legNear: L(26, -8, 90) } },
  ],
});
E.push({
  id: "lat-pulldown", name: "Lat pulldown", equipment: "Cable machine",
  primary: ["lats"], secondary: ["biceps", "rearDelts"],
  tempo: 2.8, anchor: "pelvis", anchorAt: { x: -6, y: 128 },
  props: [{ kind: "box", x: -26, y: 134, w: 34, h: 46 }, { kind: "cable", from: { x: 6, y: -8 }, to: "handNear" }],
  cues: ["Lean back slightly", "Pull the bar to your upper chest", "Let the lats stretch at the top"],
  frames: [
    { at: 0, pose: { torso: -6, armNear: L(172, 174, 174), legNear: L(90, 0, 90) } },
    { at: 0.5, pose: { torso: -14, armNear: L(16, 168, 168), legNear: L(90, 0, 90) } },
  ],
});
E.push({
  id: "dumbbell-curl", name: "Dumbbell curl", equipment: "Dumbbells",
  primary: ["biceps"], secondary: ["forearms"],
  tempo: 2.6, anchor: "ankleNear", anchorAt: { x: 0, y: 180 },
  props: [{ kind: "dumbbell", at: "handNear" }],
  cues: ["Elbows pinned to your sides", "Squeeze at the top", "Lower under control"],
  frames: [
    { at: 0, pose: { torso: 0, armNear: L(4, 4, 4), legNear: STAND } },
    { at: 0.5, pose: { torso: 0, armNear: L(8, 150, 150), legNear: STAND } },
  ],
});

// ---------------- CORE ----------------
{
  const ex = { anchor: "toeNear" as const, anchorAt: { x: -70, y: 180 } };
  const p = (t: number): Pose => ({ torso: t, head: -6, armNear: HANG, legNear: L(-t, -t, 90 - t) });
  const sh = world(ex, p(77.5)).shoulder;
  E.push({
    id: "plank", discipline: "bodyweight", name: "Plank", equipment: "Bodyweight",
    primary: ["abs"], secondary: ["glutes", "lowerBack", "frontDelts"],
    tempo: 4.0, ...ex, viewBox: [-100, 50, 200, 145],
    cues: ["Elbows under shoulders", "Squeeze glutes, tuck the ribs", "Breathe — hold the line"],
    frames: [
      { at: 0, pose: p(77.5) },
      { at: 0.5, pose: p(78.5) },
    ],
    ik: [
      { limb: "armNear", target: { x: r1(sh.x + 26), y: 177 }, bend: 1, end: 90 },
      { limb: "armFar", target: { x: r1(sh.x + 23), y: 177 }, bend: 1, end: 90 },
    ],
  });
}
E.push({
  id: "crunch", discipline: "bodyweight", name: "Crunch", equipment: "Bodyweight",
  primary: ["abs"], secondary: ["hipFlexors"],
  tempo: 2.4, anchor: "pelvis", anchorAt: { x: 12, y: 168 },
  viewBox: [-100, 60, 200, 135],
  cues: ["Lower back stays on the floor", "Curl ribs toward hips", "Exhale on the way up"],
  frames: [
    { at: 0, pose: { torso: -90, head: 10, armNear: L(100, 100, 100), legNear: L(135, -20, 90) } },
    { at: 0.5, pose: { torso: -58, head: 22, armNear: L(112, 112, 112), legNear: L(135, -20, 90) } },
  ],
});
E.push({
  id: "hanging-knee-raise", name: "Hanging knee raise", equipment: "Pull-up bar",
  primary: ["abs", "hipFlexors"], secondary: ["forearms", "lats"],
  tempo: 2.6, anchor: "handNear", anchorAt: { x: -4, y: -14 },
  viewBox: [-105, -28, 210, 216],
  props: [{ kind: "bar", x: -4, y: -14 }],
  cues: ["No swinging", "Knees to chest height", "Curl the pelvis up at the top"],
  frames: [
    { at: 0, pose: { torso: 0, armNear: L(180, 180, 180), legNear: L(8, -26, 84) } },
    { at: 0.5, pose: { torso: -8, armNear: L(180, 180, 180), legNear: L(104, 12, 80) } },
  ],
});

// ---------------- Helpers (bodyweight / boxing / tennis) ----------------
/** atan2 angles wrap at ±180°; keep the lower segment within 180° of the upper so poses blend the short way. */
const near = (a: number, ref: number) => a + 360 * Math.round((ref - a) / 360);
/** Leg angles that put the ankle at (x, y) from the pelvis (y down). bend +1 folds the knee forward. */
function legTo(x: number, y: number, end = 90, bend: 1 | -1 = 1): Limb {
  const s = twoBone({ x: 0, y: 0 }, { x, y }, 44, 42, bend);
  return L(r1(s.upper), r1(near(s.lower, s.upper)), end);
}
/** Arm angles that put the wrist at (x, y) from the shoulder. bend -1 folds the elbow down/back. */
function armTo(x: number, y: number, end: number, bend: 1 | -1 = -1): Limb {
  const s = twoBone({ x: 0, y: 0 }, { x, y }, 30, 26, bend);
  return L(r1(s.upper), r1(near(s.lower, s.upper)), end);
}
/** How far a foot at `end` degrees lifts its ankle when the toe touches the floor. */
const toeLift = (end: number) => 14 * Math.cos((end * Math.PI) / 180);
const GLOVES: Prop[] = [{ kind: "glove", at: "handFar" }, { kind: "glove", at: "handNear" }];
const RACKET_NEAR: Prop[] = [{ kind: "racket", at: "handNear" }];

// ---------------- BODYWEIGHT ----------------
E.push({
  id: "bodyweight-squat", discipline: "bodyweight", name: "Bodyweight squat", equipment: "Bodyweight",
  primary: ["quads", "glutes"], secondary: ["hamstrings", "abs"],
  tempo: 2.8, anchor: "ankleNear", anchorAt: { x: -8, y: 180 },
  cues: ["Feet shoulder-width, toes slightly out", "Reach the arms forward as you sit back", "Thighs to parallel, then stand tall"],
  frames: [
    { at: 0, pose: { torso: 2, armNear: L(8, 8, 8), legNear: STAND } },
    { at: 0.5, pose: { torso: 34, armNear: L(92, 92, 92), legNear: L(94, -38, 90) } },
  ],
});
{
  // Back toe stays planted; the near leg steps out and back.
  const h = 46;
  const backEnd = 28;
  const lunge: Pose = {
    torso: 3, armNear: L(4, 4, 4),
    legNear: legTo(40, h, 90),
    legFar: legTo(-44 - 14 * Math.sin((backEnd * Math.PI) / 180), h - toeLift(backEnd), backEnd),
  };
  E.push({
    id: "forward-lunge", discipline: "bodyweight", name: "Forward lunge", equipment: "Bodyweight",
    primary: ["quads", "glutes"], secondary: ["hamstrings", "calves"],
    tempo: 3.0, anchor: "toeFar", anchorAt: { x: -34, y: 180 },
    cues: ["Long step forward, torso tall", "Both knees to about 90°", "Push off the front heel to step back"],
    frames: [
      { at: 0, pose: { torso: 0, armNear: HANG, legNear: STAND, legFar: STAND } },
      { at: 0.5, pose: lunge },
    ],
  });
}
E.push({
  id: "jump-squat", discipline: "bodyweight", name: "Jump squat", equipment: "Bodyweight",
  primary: ["quads", "glutes", "calves"], secondary: ["hamstrings", "abs"],
  tempo: 1.9, anchor: "ankleNear", anchorAt: { x: -8, y: 180 }, viewBox: [-110, -42, 220, 230],
  cues: ["Sit into a half squat", "Swing the arms and explode up", "Land soft, straight back into the next rep"],
  frames: [
    { at: 0, pose: { torso: 32, armNear: L(-38, -38, -38), legNear: L(88, -36, 90) } },
    { at: 0.35, pose: { torso: 2, armNear: L(142, 148, 148), legNear: L(2, 0, 42), offset: { x: 0, y: -30 } } },
    { at: 0.6, pose: { torso: 12, armNear: L(60, 60, 60), legNear: L(36, -14, 90) } },
  ],
});
{
  const ex = { anchor: "toeNear" as const, anchorAt: { x: 30, y: 180 } };
  const squatBase: Pose = { torso: 74, armNear: HANG, legNear: L(80, -30, 90) };
  const sqSh = world(ex, squatBase).shoulder;
  const squat: Pose = { ...squatBase, armNear: armTo(4, 177 - sqSh.y, 90, 1) };
  const squatWrist = world(ex, squat).wristNear;
  const plankBase: Pose = { torso: 71, armNear: HANG, legNear: L(-71, -71, 19) };
  const plSh = world(ex, plankBase).shoulder;
  const plankArm = armTo(2, 177 - plSh.y, 90, -1);
  const plankWrist = world(ex, { ...plankBase, armNear: plankArm }).wristNear;
  const plank: Pose = { ...plankBase, armNear: plankArm, offset: { x: r1(squatWrist.x - plankWrist.x), y: 0 } };
  E.push({
    id: "burpee", discipline: "bodyweight", name: "Burpee", equipment: "Bodyweight",
    primary: ["quads", "chest"], secondary: ["glutes", "frontDelts", "abs", "calves"],
    tempo: 3.4, ...ex, viewBox: [-110, -50, 230, 240],
    cues: ["Squat and plant the hands", "Jump the feet back to a plank", "Jump the feet in, then up with arms overhead"],
    frames: [
      { at: 0, pose: { torso: 0, armNear: HANG, legNear: STAND } },
      { at: 0.18, pose: squat },
      { at: 0.38, pose: plank },
      { at: 0.56, pose: squat },
      { at: 0.76, pose: { torso: -2, armNear: L(168, 172, 172), legNear: L(0, 0, 40), offset: { x: 0, y: -20 } } },
    ],
  });
}
{
  // Hands planted and arms straight; the knees drive in turn.
  const ex = { anchor: "wristNear" as const, anchorAt: { x: 44, y: 177 } };
  const base: Pose = { torso: 72, armNear: L(0, 0, 90), legNear: STAND };
  const j = world(ex, base);
  const floorDy = 177 + 3 - j.pelvis.y;
  const back = legTo(-Math.sqrt(85.5 ** 2 - (floorDy - toeLift(20)) ** 2), floorDy - toeLift(20), 20);
  const drive = legTo(8, floorDy - 20, 40);
  // Mid-switch: both feet skim just above the floor as the legs pass.
  const passBack = legTo(-50, floorDy - toeLift(30) - 6, 30);
  const passIn = legTo(-22, floorDy - 30, 50);
  E.push({
    id: "mountain-climber", discipline: "bodyweight", name: "Mountain climber", equipment: "Bodyweight",
    primary: ["abs", "hipFlexors"], secondary: ["frontDelts", "quads", "obliques"],
    tempo: 1.0, ...ex, viewBox: [-100, 40, 200, 150],
    cues: ["Hands under shoulders, hips level", "Drive one knee toward the chest", "Switch legs fast without bouncing the hips"],
    frames: [
      { at: 0, pose: { ...base, legNear: drive, legFar: back } },
      { at: 0.25, pose: { ...base, legNear: passBack, legFar: passIn } },
      { at: 0.5, pose: { ...base, legNear: back, legFar: drive } },
      { at: 0.75, pose: { ...base, legNear: passIn, legFar: passBack } },
    ],
  });
}
{
  const stance = L(0, 0, 62);
  const knee = L(88, 4, 66);
  const armBack = L(-36, 40, 40);
  const armFwd = L(34, 125, 125);
  E.push({
    id: "high-knees", discipline: "bodyweight", name: "High knees", equipment: "Bodyweight",
    primary: ["hipFlexors", "quads"], secondary: ["calves", "abs", "glutes"],
    tempo: 1.1, anchor: "pelvis", anchorAt: { x: -6, y: 180 - 86 - toeLift(62) },
    cues: ["Stay on the balls of the feet", "Knees up to hip height", "Pump the arms opposite to the legs"],
    frames: [
      { at: 0, pose: { torso: 4, armNear: armBack, armFar: armFwd, legNear: knee, legFar: stance } },
      { at: 0.25, pose: { torso: 2, armNear: L(0, 80, 80), armFar: L(0, 80, 80), legNear: stance, legFar: stance } },
      { at: 0.5, pose: { torso: 4, armNear: armFwd, armFar: armBack, legNear: stance, legFar: knee } },
      { at: 0.75, pose: { torso: 2, armNear: L(0, 80, 80), armFar: L(0, 80, 80), legNear: stance, legFar: stance } },
    ],
  });
}
{
  // On all fours: wrists under shoulders, knees under hips; the opposite arm and leg reach long.
  const ex = { anchor: "pelvis" as const, anchorAt: { x: -12, y: 131 } };
  const torso = 76.5;
  const support = L(0, 0, 90);
  const kneel = L(0, -90, -90);
  const sh = world(ex, { torso, armNear: support, legNear: kneel }).shoulder;
  const arm = armTo(0, 177 - sh.y, 90);
  const reachArm = L(94, 94, 94);
  const reachLeg = L(-94, -94, -100);
  const table: Pose = { torso, head: -10, armNear: arm, legNear: kneel };
  E.push({
    id: "bird-dog", discipline: "bodyweight", name: "Bird dog", equipment: "Bodyweight",
    primary: ["glutes", "lowerBack"], secondary: ["abs", "frontDelts", "hamstrings"],
    tempo: 4.0, ...ex, viewBox: [-118, 40, 236, 150],
    cues: ["Wrists under shoulders, knees under hips", "Reach the opposite arm and leg long", "Keep the hips square — no rotation"],
    frames: [
      { at: 0, pose: table },
      { at: 0.25, pose: { ...table, armNear: reachArm, armFar: arm, legNear: kneel, legFar: reachLeg } },
      { at: 0.5, pose: table },
      { at: 0.75, pose: { ...table, armNear: arm, armFar: reachArm, legNear: reachLeg, legFar: kneel } },
    ],
  });
}

// ---------------- BOXING ----------------
// Orthodox stance, side view from the lead side: the near arm and leg are the lead (left) side,
// the far arm and leg the rear (right) side. Both fists wear gloves.
const boxing = (() => {
  const leadGuard = armTo(22, -6, 150);
  const rearGuard = armTo(17, -9, 160);
  const rearEnd = 74;
  const legsAt = (drop: number, rearHeel = rearEnd) => ({
    legNear: legTo(14, 82 - drop, 90),
    legFar: legTo(-26, 82 - drop - toeLift(rearHeel), rearHeel),
  });
  const guard: Pose = { torso: 8, head: 8, armNear: leadGuard, armFar: rearGuard, ...legsAt(0) };
  return { leadGuard, rearGuard, legsAt, guard };
})();
const BOX = { anchor: "ankleNear" as const, anchorAt: { x: 14, y: 180 }, props: GLOVES };
E.push({
  id: "boxing-stance", discipline: "boxing", name: "Boxing stance bounce", equipment: "Gloves (optional)",
  primary: ["calves"], secondary: ["quads", "frontDelts"],
  tempo: 0.8, ...BOX,
  cues: ["Lead foot forward, rear heel light", "Hands up at the cheekbones, elbows in", "Small, springy bounces on the balls of the feet"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.5, pose: { ...boxing.guard, legNear: L(boxing.guard.legNear.upper - 2, boxing.guard.legNear.lower, 70), legFar: L(boxing.guard.legFar!.upper, boxing.guard.legFar!.lower, 60), offset: { x: 0, y: -6 } } },
  ],
});
E.push({
  id: "jab", discipline: "boxing", name: "Jab", equipment: "Gloves (optional)",
  primary: ["frontDelts", "triceps"], secondary: ["obliques", "chest", "calves"],
  tempo: 1.4, ...BOX,
  cues: ["Snap the lead hand straight out from the chin", "Turn the fist over as the arm locks", "Bring it straight back to the guard"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.25, pose: { ...boxing.guard, torso: 13, head: 12, armNear: armTo(52, -4, 92) } },
    { at: 0.55, pose: boxing.guard },
  ],
});
E.push({
  id: "cross", discipline: "boxing", name: "Cross", equipment: "Gloves (optional)",
  primary: ["obliques", "frontDelts", "triceps"], secondary: ["chest", "calves", "glutes"],
  tempo: 1.6, ...BOX,
  cues: ["Pivot the rear foot and turn the hip through", "Rear hand travels straight from the chin", "Lead hand stays home on the guard"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.28, pose: { ...boxing.guard, torso: 20, head: 10, armFar: armTo(53, 0, 92), ...boxing.legsAt(0, 48) } },
    { at: 0.6, pose: boxing.guard },
  ],
});
E.push({
  id: "uppercut", discipline: "boxing", name: "Uppercut", equipment: "Gloves (optional)",
  primary: ["frontDelts", "quads"], secondary: ["biceps", "glutes", "obliques"],
  tempo: 1.8, ...BOX,
  cues: ["Dip the knees and drop the lead shoulder", "Drive up from the legs, fist rising palm-up", "Elbow stays bent — don't loop it"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.25, pose: { ...boxing.guard, torso: 18, head: 10, armNear: armTo(16, 26, 140), ...boxing.legsAt(9) } },
    { at: 0.48, pose: { ...boxing.guard, torso: 0, head: 4, armNear: armTo(22, -15, 174), ...boxing.legsAt(0, 60) } },
    { at: 0.75, pose: boxing.guard },
  ],
});
E.push({
  id: "bob-and-weave", discipline: "boxing", name: "Bob and weave", equipment: "Gloves (optional)",
  primary: ["quads", "glutes"], secondary: ["obliques", "abs", "hamstrings"],
  tempo: 1.8, ...BOX,
  cues: ["Bend at the knees, not the waist", "Roll the head under in a U", "Eyes on the opponent, hands up throughout"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.4, pose: { ...boxing.guard, torso: 26, head: 14, ...boxing.legsAt(26) } },
  ],
});
E.push({
  id: "jab-cross", discipline: "boxing", name: "Jab–cross combo", equipment: "Gloves (optional)",
  primary: ["frontDelts", "triceps", "obliques"], secondary: ["chest", "calves", "glutes"],
  tempo: 2.0, ...BOX,
  cues: ["Jab, and as it comes back throw the cross", "Exhale sharply on each punch", "Back to a tight guard after the pair"],
  frames: [
    { at: 0, pose: boxing.guard },
    { at: 0.16, pose: { ...boxing.guard, torso: 13, head: 12, armNear: armTo(52, -4, 92) } },
    { at: 0.34, pose: boxing.guard },
    { at: 0.52, pose: { ...boxing.guard, torso: 20, head: 10, armFar: armTo(53, 0, 92), ...boxing.legsAt(0, 48) } },
    { at: 0.72, pose: boxing.guard },
  ],
});


// ---------------- TENNIS ----------------
// A right-hander seen from the right: the near arm holds the racket; the far (left) side faces the net.
const tennis = (() => {
  /** Both feet on the floor: near ankle at nx, far ankle at fx (pelvis frame), pelvis `h` above the ankles. */
  const feet = (nx: number, fx: number, h: number, nearEnd = 90, farEnd = 90) => ({
    legNear: legTo(nx, h - toeLift(nearEnd) + 0, nearEnd),
    legFar: legTo(fx, h - toeLift(farEnd), farEnd),
  });
  // Ready: racket out in front, held by both hands, racket head up.
  const readyArms = { armNear: L(24, 78, 150), armFar: L(30, 84, 84) };
  return { feet, readyArms };
})();
E.push({
  id: "split-step", discipline: "tennis", name: "Ready position split step", equipment: "Racket",
  primary: ["calves", "quads"], secondary: ["glutes", "hamstrings"],
  tempo: 1.4, anchor: "ankleNear", anchorAt: { x: 4, y: 180 }, props: RACKET_NEAR,
  cues: ["Athletic stance, racket up in front", "Small hop as the opponent strikes", "Land wide on the balls of the feet, ready to push"],
  frames: [
    { at: 0, pose: { torso: 20, head: -6, ...tennis.readyArms, ...tennis.feet(6, -8, 76) } },
    { at: 0.35, pose: { torso: 12, head: -4, ...tennis.readyArms, legNear: L(4, -2, 50), legFar: L(-6, -4, 50), offset: { x: 0, y: -10 } } },
    { at: 0.6, pose: { torso: 24, head: -8, ...tennis.readyArms, ...tennis.feet(16, -18, 66, 76, 76) } },
  ],
});
{
  // Neutral stance: the far (left) foot steps toward the net, the near (right) foot stays back.
  const stance = tennis.feet(-22, 20, 78);
  E.push({
    id: "forehand", discipline: "tennis", name: "Forehand", equipment: "Racket",
    primary: ["obliques", "frontDelts"], secondary: ["chest", "forearms", "quads"],
    tempo: 2.2, anchor: "ankleFar", anchorAt: { x: 22, y: 180 }, props: RACKET_NEAR,
    viewBox: [-110, -30, 220, 220],
    cues: ["Turn the shoulders and take the racket back early", "Swing low to high, contact in front of the front hip", "Finish over the opposite shoulder"],
    frames: [
      { at: 0, pose: { torso: 6, armNear: L(-40, -95, 210), armFar: L(72, 96, 96), ...stance } },
      { at: 0.32, pose: { torso: 12, armNear: L(36, 82, 96), armFar: L(40, 110, 110), ...stance } },
      { at: 0.52, pose: { torso: 4, armNear: L(150, 215, 262), armFar: L(20, 140, 140), ...tennis.feet(-22, 20, 80, 50) } },
      { at: 0.8, pose: { torso: 14, ...tennis.readyArms, ...stance } },
    ],
  });
}
{
  // Closed stance for the two-handed backhand: the near (right) foot steps across toward the net.
  const stance = tennis.feet(20, -22, 78);
  const both = (arm: Limb) => ({ armNear: arm, armFar: L(arm.upper + 6, arm.lower + 4, arm.end) });
  E.push({
    id: "backhand", discipline: "tennis", name: "Two-handed backhand", equipment: "Racket",
    primary: ["obliques", "rearDelts"], secondary: ["triceps", "forearms", "glutes"],
    tempo: 2.2, anchor: "ankleNear", anchorAt: { x: 20, y: 180 }, props: RACKET_NEAR,
    viewBox: [-110, -30, 220, 220],
    cues: ["Both hands on the grip, turn the shoulders fully", "Step across and swing through the ball together", "Finish high with both hands over the shoulder"],
    frames: [
      { at: 0, pose: { torso: 10, ...both(L(-26, -60, 250)), ...stance } },
      { at: 0.32, pose: { torso: 14, ...both(L(40, 84, 94)), ...stance } },
      { at: 0.52, pose: { torso: 0, ...both(L(160, 228, 320)), ...tennis.feet(20, -22, 80, 90, 50) } },
      { at: 0.8, pose: { torso: 14, ...tennis.readyArms, ...stance } },
    ],
  });
}
{
  const stance = tennis.feet(-16, 14, 84);
  E.push({
    id: "serve", discipline: "tennis", name: "Serve", equipment: "Racket, ball",
    primary: ["frontDelts", "obliques"], secondary: ["lats", "triceps", "calves", "abs"],
    tempo: 3.0, anchor: "ankleFar", anchorAt: { x: -14, y: 180 }, props: RACKET_NEAR,
    viewBox: [-140, -76, 268, 266],
    cues: ["Toss arm lifts straight up, racket into the trophy position", "Bend the knees, then drive up to the ball", "Reach high, snap through and finish across the body"],
    frames: [
      { at: 0, pose: { torso: 4, armNear: L(22, 60, 100), armFar: L(26, 66, 66), ...stance } },
      { at: 0.3, pose: { torso: -16, head: -14, armNear: L(248, 168, 190), armFar: L(172, 174, 174), ...tennis.feet(-14, 16, 72, 66) } },
      { at: 0.42, pose: { torso: -12, head: -14, armNear: L(210, 350, 360), armFar: L(150, 160, 160), ...tennis.feet(-14, 16, 70, 66) } },
      { at: 0.55, pose: { torso: 8, head: -12, armNear: L(172, 174, 176), armFar: L(40, 80, 80), legNear: L(-10, -16, 40), legFar: L(4, 0, 40), offset: { x: 6, y: -12 } } },
      { at: 0.75, pose: { torso: 36, head: 4, armNear: L(8, 10, -20), armFar: L(30, 90, 90), legNear: legTo(-56, 52, 30), legFar: legTo(8, 82, 90), offset: { x: 14, y: 0 } } },
    ],
  });
}
{
  const stance = tennis.feet(-18, 16, 80);
  E.push({
    id: "overhead-smash", discipline: "tennis", name: "Overhead smash", equipment: "Racket",
    primary: ["frontDelts", "lats"], secondary: ["obliques", "triceps", "calves"],
    tempo: 2.4, anchor: "ankleFar", anchorAt: { x: -12, y: 180 }, props: RACKET_NEAR,
    viewBox: [-140, -76, 268, 266],
    cues: ["Turn sideways and point the free hand at the ball", "Racket cocked behind the head, elbow high", "Scissor-kick up and hit down through the ball"],
    frames: [
      { at: 0, pose: { torso: -8, head: -18, armNear: L(-120, 160, 190), armFar: L(150, 156, 156), ...stance } },
      { at: 0.3, pose: { torso: -12, head: -18, armNear: L(-150, 348, 360), armFar: L(152, 158, 158), ...tennis.feet(-18, 16, 72, 70) } },
      { at: 0.48, pose: { torso: 10, head: -10, armNear: L(-200, 164, 168), armFar: L(30, 80, 80), legNear: L(20, -40, 50), legFar: L(-24, -30, 40), offset: { x: 4, y: -16 } } },
      { at: 0.7, pose: { torso: 34, head: 4, armNear: L(-345, 20, 30), armFar: L(20, 80, 80), legNear: legTo(-40, 70, 60), legFar: legTo(10, 80, 90) } },
    ],
  });
}
{
  // Step in with the near (right) leg and punch the racket forward, head up.
  const backEnd = 30;
  const ready: Pose = { torso: 16, head: -6, ...tennis.readyArms, legNear: L(16, -10, 90), legFar: L(16, -10, 90) };
  const lunge: Pose = {
    torso: 14, head: -8,
    armNear: L(58, 104, 152), armFar: L(-30, 20, 20),
    legNear: legTo(42, 48, 90),
    legFar: legTo(-44 - 14 * Math.sin((backEnd * Math.PI) / 180), 48 - toeLift(backEnd), backEnd),
  };
  E.push({
    id: "lunge-volley", discipline: "tennis", name: "Lunge volley", equipment: "Racket",
    primary: ["quads", "frontDelts"], secondary: ["glutes", "forearms", "obliques"],
    tempo: 2.2, anchor: "toeFar", anchorAt: { x: -40, y: 180 }, props: RACKET_NEAR,
    viewBox: [-110, -30, 220, 220],
    cues: ["Racket head up, out in front", "Step in and block — no backswing", "Bend the front knee to get low to the ball"],
    frames: [
      { at: 0, pose: ready },
      { at: 0.4, pose: lunge },
      { at: 0.62, pose: lunge },
    ],
  });
}

// Compact JSON: one keyframe per line keeps diffs readable. `discipline` follows the name.
const lines = E.map((def) => {
  const { id, name, discipline, ...more } = def;
  const e = { id, name, discipline: discipline ?? "gym", ...more };
  const { frames, ...rest } = e;
  const head = JSON.stringify(rest, null, 2).replace(/\n}$/, "");
  const fr = frames.map((f) => `      ${JSON.stringify(f)}`).join(",\n");
  return `${head},\n  "frames": [\n${fr}\n  ]\n}`.replace(/^/gm, "  ");
});
writeFileSync(OUT, `[\n${lines.join(",\n")}\n]\n`);
console.log(`wrote ${E.length} exercises`);
