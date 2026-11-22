/**
 * Kokka exercise figure engine (pure, platform-neutral).
 *
 * An exercise is a looping sequence of side-view poses. A pose is a set of
 * ABSOLUTE segment angles in degrees, measured from straight down, positive =
 * rotated toward the direction the figure faces (+x). The torso angle is
 * measured from straight UP (0 = upright, +90 = leaning fully forward).
 *
 * Forward kinematics builds every joint from the pelvis, then the whole figure
 * is translated so the exercise's `anchor` joint sits at `anchorAt` — that is
 * what keeps feet planted in a squat or hands on the bar in a pull-up while
 * the angles change. The iOS app ports exactly this file's maths; see
 * fitness/README.md. Keep the two in step.
 */

export type Vec = { x: number; y: number };

export type Limb = { upper: number; lower: number; end: number };

export type Pose = {
  torso: number;
  head?: number; // relative to torso, + = chin down/forward
  armNear: Limb; // shoulder→elbow, elbow→wrist, wrist→hand (absolute)
  armFar?: Limb;
  legNear: Limb; // hip→knee, knee→ankle, ankle→toe (absolute; foot ≈ 90)
  legFar?: Limb;
  /**
   * World-space shift of the whole figure (y down), added to `anchorAt`. Lets a
   * jump leave the floor or a burpee kick the feet back while the anchor stays
   * the same joint. Interpolated like the angles; IK targets do not move.
   */
  offset?: Vec;
};

export type JointName =
  | "pelvis"
  | "neck"
  | "headCenter"
  | "shoulder"
  | "elbowNear"
  | "wristNear"
  | "handNear"
  | "elbowFar"
  | "wristFar"
  | "handFar"
  | "kneeNear"
  | "ankleNear"
  | "toeNear"
  | "kneeFar"
  | "ankleFar"
  | "toeFar";

export type Joints = Record<JointName, Vec>;

/** Segment lengths in figure units (figure ≈ 175 units tall standing). */
export const LENGTH = {
  torso: 52,
  neck: 7,
  headRadius: 10,
  shoulderDrop: 5, // shoulder sits this far below the neck base along the torso
  upperArm: 30,
  forearm: 26,
  hand: 7,
  thigh: 44,
  shin: 42,
  foot: 14,
} as const;

/** Drawn thickness of each segment (stroke width, round caps). */
export const WIDTH = {
  torso: 24,
  neck: 8,
  upperArm: 10,
  forearm: 8,
  hand: 6,
  thigh: 15,
  shin: 11,
  foot: 6,
} as const;

const rad = (deg: number) => (deg * Math.PI) / 180;

/** Unit vector for an absolute limb angle (0 = down, + = forward). */
export function limbDir(angle: number): Vec {
  return { x: Math.sin(rad(angle)), y: Math.cos(rad(angle)) };
}

/** Unit vector pointing from pelvis to neck for a torso angle (0 = up). */
export function torsoDir(angle: number): Vec {
  return { x: Math.sin(rad(angle)), y: -Math.cos(rad(angle)) };
}

const add = (a: Vec, d: Vec, len: number): Vec => ({ x: a.x + d.x * len, y: a.y + d.y * len });

/** Forward kinematics with the pelvis at the origin. */
export function solve(pose: Pose): Joints {
  const pelvis = { x: 0, y: 0 };
  const up = torsoDir(pose.torso);
  const neck = add(pelvis, up, LENGTH.torso);
  const shoulder = add(neck, up, -LENGTH.shoulderDrop);
  const headDir = torsoDir(pose.torso + (pose.head ?? 0));
  const headCenter = add(neck, headDir, LENGTH.neck + LENGTH.headRadius);

  const arm = (limb: Limb) => {
    const elbow = add(shoulder, limbDir(limb.upper), LENGTH.upperArm);
    const wrist = add(elbow, limbDir(limb.lower), LENGTH.forearm);
    const hand = add(wrist, limbDir(limb.end), LENGTH.hand);
    return { elbow, wrist, hand };
  };
  const leg = (limb: Limb) => {
    const knee = add(pelvis, limbDir(limb.upper), LENGTH.thigh);
    const ankle = add(knee, limbDir(limb.lower), LENGTH.shin);
    const toe = add(ankle, limbDir(limb.end), LENGTH.foot);
    return { knee, ankle, toe };
  };

  const an = arm(pose.armNear);
  const af = arm(pose.armFar ?? pose.armNear);
  const ln = leg(pose.legNear);
  const lf = leg(pose.legFar ?? pose.legNear);

  return {
    pelvis,
    neck,
    headCenter,
    shoulder,
    elbowNear: an.elbow,
    wristNear: an.wrist,
    handNear: an.hand,
    elbowFar: af.elbow,
    wristFar: af.wrist,
    handFar: af.hand,
    kneeNear: ln.knee,
    ankleNear: ln.ankle,
    toeNear: ln.toe,
    kneeFar: lf.knee,
    ankleFar: lf.ankle,
    toeFar: lf.toe,
  };
}

/** Translates the solved figure so `anchor` lands on `at`. */
export function anchorJoints(joints: Joints, anchor: JointName, at: Vec): Joints {
  const dx = at.x - joints[anchor].x;
  const dy = at.y - joints[anchor].y;
  const out = {} as Joints;
  for (const k of Object.keys(joints) as JointName[]) {
    out[k] = { x: joints[k].x + dx, y: joints[k].y + dy };
  }
  return out;
}

// --- Interpolation -----------------------------------------------------------

const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
const lerpLimb = (a: Limb, b: Limb, t: number): Limb => ({
  upper: lerp(a.upper, b.upper, t),
  lower: lerp(a.lower, b.lower, t),
  end: lerp(a.end, b.end, t),
});

export function lerpPose(a: Pose, b: Pose, t: number): Pose {
  return {
    torso: lerp(a.torso, b.torso, t),
    head: lerp(a.head ?? 0, b.head ?? 0, t),
    armNear: lerpLimb(a.armNear, b.armNear, t),
    armFar: lerpLimb(a.armFar ?? a.armNear, b.armFar ?? b.armNear, t),
    legNear: lerpLimb(a.legNear, b.legNear, t),
    legFar: lerpLimb(a.legFar ?? a.legNear, b.legFar ?? b.legNear, t),
    offset: { x: lerp(a.offset?.x ?? 0, b.offset?.x ?? 0, t), y: lerp(a.offset?.y ?? 0, b.offset?.y ?? 0, t) },
  };
}

/** Smooth ease-in-out so every rep accelerates and settles like a real lift. */
export const ease = (t: number) => 0.5 - 0.5 * Math.cos(Math.PI * t);

export type Keyframe = { at: number; pose: Pose };

/**
 * Pose at loop phase `phase` ∈ [0, 1). Keyframes are sorted by `at` in
 * [0, 1); the segment from the last keyframe wraps to the first, so the loop
 * is seamless.
 */
export function poseAt(frames: Keyframe[], phase: number): Pose {
  if (frames.length === 1) return frames[0].pose;
  const p = ((phase % 1) + 1) % 1;
  for (let i = 0; i < frames.length; i++) {
    const a = frames[i];
    const b = frames[(i + 1) % frames.length];
    const start = a.at;
    const end = i + 1 < frames.length ? b.at : 1 + frames[0].at;
    const q = p < start && i === frames.length - 1 ? p + 1 : p;
    if (q >= start && q < end) {
      return lerpPose(a.pose, b.pose, ease((q - start) / (end - start)));
    }
  }
  return frames[0].pose;
}

// --- Muscles ------------------------------------------------------------------

export type MuscleId =
  | "chest"
  | "frontDelts"
  | "rearDelts"
  | "traps"
  | "lats"
  | "lowerBack"
  | "abs"
  | "obliques"
  | "biceps"
  | "triceps"
  | "forearms"
  | "glutes"
  | "hipFlexors"
  | "quads"
  | "hamstrings"
  | "calves";

export const MUSCLE_LABEL: Record<MuscleId, string> = {
  chest: "Chest",
  frontDelts: "Front delts",
  rearDelts: "Rear delts",
  traps: "Traps",
  lats: "Lats",
  lowerBack: "Lower back",
  abs: "Abs",
  obliques: "Obliques",
  biceps: "Biceps",
  triceps: "Triceps",
  forearms: "Forearms",
  glutes: "Glutes",
  hipFlexors: "Hip flexors",
  quads: "Quads",
  hamstrings: "Hamstrings",
  calves: "Calves",
};

export const MUSCLE_GROUP: Record<MuscleId, "Push" | "Pull" | "Legs" | "Core"> = {
  chest: "Push",
  frontDelts: "Push",
  triceps: "Push",
  rearDelts: "Pull",
  traps: "Pull",
  lats: "Pull",
  biceps: "Pull",
  forearms: "Pull",
  lowerBack: "Core",
  abs: "Core",
  obliques: "Core",
  hipFlexors: "Core",
  glutes: "Legs",
  quads: "Legs",
  hamstrings: "Legs",
  calves: "Legs",
};

type SegmentKey = "torso" | "upperArm" | "forearm" | "thigh" | "shin";

/**
 * Where each muscle sits: on which segment, on the front (+1) or back (-1)
 * face, and over which fraction of the segment's length (0 = the end nearer
 * the pelvis/shoulder).
 */
export const MUSCLE_SHAPE: Record<MuscleId, { seg: SegmentKey; side: 1 | -1; from: number; to: number; inset?: number }> = {
  chest: { seg: "torso", side: 1, from: 0.6, to: 0.88 },
  abs: { seg: "torso", side: 1, from: 0.12, to: 0.55 },
  // The obliques wrap the waist, so in side view they sit on the torso's midline.
  obliques: { seg: "torso", side: 1, from: 0.2, to: 0.54, inset: 0.12 },
  lats: { seg: "torso", side: -1, from: 0.42, to: 0.8 },
  lowerBack: { seg: "torso", side: -1, from: 0.08, to: 0.38 },
  traps: { seg: "torso", side: -1, from: 0.86, to: 1.08 },
  frontDelts: { seg: "upperArm", side: 1, from: -0.05, to: 0.28 },
  rearDelts: { seg: "upperArm", side: -1, from: -0.05, to: 0.28 },
  biceps: { seg: "upperArm", side: 1, from: 0.3, to: 0.85 },
  triceps: { seg: "upperArm", side: -1, from: 0.25, to: 0.85 },
  forearms: { seg: "forearm", side: 1, from: 0.08, to: 0.6, inset: 0.1 },
  glutes: { seg: "thigh", side: -1, from: -0.12, to: 0.2 },
  hipFlexors: { seg: "thigh", side: 1, from: -0.08, to: 0.18 },
  quads: { seg: "thigh", side: 1, from: 0.22, to: 0.88 },
  hamstrings: { seg: "thigh", side: -1, from: 0.25, to: 0.88 },
  calves: { seg: "shin", side: -1, from: 0.08, to: 0.55 },
};

export type Capsule = { a: Vec; b: Vec; width: number };

/**
 * The highlight capsule for one muscle on the near or far side. The capsule
 * runs along the segment, pushed toward its front or back face.
 */
export function muscleCapsule(j: Joints, pose: Pose, muscle: MuscleId, near: boolean): Capsule {
  const s = MUSCLE_SHAPE[muscle];
  const arm = near ? pose.armNear : pose.armFar ?? pose.armNear;
  const leg = near ? pose.legNear : pose.legFar ?? pose.legNear;

  let start: Vec;
  let end: Vec;
  let normal: Vec;
  let width: number;

  switch (s.seg) {
    case "torso":
      start = j.pelvis;
      end = j.neck;
      // Front of the torso faces +x when upright, +y when leaning fully forward.
      normal = { x: Math.cos(rad(pose.torso)), y: Math.sin(rad(pose.torso)) };
      width = WIDTH.torso;
      break;
    case "upperArm":
      start = j.shoulder;
      end = near ? j.elbowNear : j.elbowFar;
      normal = { x: Math.cos(rad(arm.upper)), y: -Math.sin(rad(arm.upper)) };
      width = WIDTH.upperArm;
      break;
    case "forearm":
      start = near ? j.elbowNear : j.elbowFar;
      end = near ? j.wristNear : j.wristFar;
      normal = { x: Math.cos(rad(arm.lower)), y: -Math.sin(rad(arm.lower)) };
      width = WIDTH.forearm;
      break;
    case "thigh":
      start = j.pelvis;
      end = near ? j.kneeNear : j.kneeFar;
      normal = { x: Math.cos(rad(leg.upper)), y: -Math.sin(rad(leg.upper)) };
      width = WIDTH.thigh;
      break;
    case "shin":
      start = near ? j.kneeNear : j.kneeFar;
      end = near ? j.ankleNear : j.ankleFar;
      normal = { x: Math.cos(rad(leg.lower)), y: -Math.sin(rad(leg.lower)) };
      width = WIDTH.shin;
      break;
  }

  const offset = width * (0.22 - (s.inset ?? 0)) * s.side;
  const along = (f: number): Vec => ({
    x: start.x + (end.x - start.x) * f + normal.x * offset,
    y: start.y + (end.y - start.y) * f + normal.y * offset,
  });
  return { a: along(s.from), b: along(s.to), width: width * 0.58 };
}

// --- Exercises ------------------------------------------------------------------

export type Prop =
  | { kind: "barbell"; at: "handNear" | "wristNear" | "upperBack" }
  | { kind: "dumbbell"; at: "handNear" | "wristNear" }
  | { kind: "kettlebell"; at: "handNear" }
  | { kind: "bench"; x: number; y: number; w: number; h: number; angle?: number }
  | { kind: "bar"; x: number; y: number }
  | { kind: "cable"; from: Vec; to: "handNear" }
  | { kind: "box"; x: number; y: number; w: number; h: number }
  | { kind: "racket"; at: HandName }
  | { kind: "glove"; at: HandName };

export type HandName = "handNear" | "handFar";

/** True for a prop held in the far hand: it is drawn with the far arm, behind the torso. */
export const isFarHandProp = (p: Prop) => (p.kind === "racket" || p.kind === "glove") && p.at === "handFar";

export type Discipline = "gym" | "bodyweight" | "boxing" | "tennis";
export const DISCIPLINES: Discipline[] = ["gym", "bodyweight", "boxing", "tennis"];
export const DISCIPLINE_LABEL: Record<Discipline, string> = {
  gym: "Gym",
  bodyweight: "Bodyweight",
  boxing: "Boxing",
  tennis: "Tennis",
};

/** Racket geometry: the handle runs on from the hand along the wrist→hand line, then the head. */
export const RACKET = { handle: 18, headRadiusAlong: 15, headRadiusAcross: 10 } as const;
/** Glove geometry: a ball over the fist, centred at this fraction of the wrist→hand segment. */
export const GLOVE = { radius: 8.5, along: 0.9 } as const;

const wristOf = (j: Joints, at: HandName) => (at === "handNear" ? j.wristNear : j.wristFar);

/**
 * A held racket: `grip` is the hand, `throat` where the handle meets the head,
 * `head` the centre of the oval head, `angle` its long axis in degrees (SVG
 * rotation, from +x toward +y).
 */
export function racketAt(j: Joints, at: HandName) {
  const w = wristOf(j, at);
  const h = j[at];
  const len = Math.hypot(h.x - w.x, h.y - w.y) || 1;
  const d = { x: (h.x - w.x) / len, y: (h.y - w.y) / len };
  const throat = add(h, d, RACKET.handle);
  const head = add(throat, d, RACKET.headRadiusAlong);
  return { grip: h, throat, head, angle: deg(Math.atan2(d.y, d.x)) };
}

/** Centre of a boxing glove worn on that hand. */
export function gloveAt(j: Joints, at: HandName): Vec {
  const w = wristOf(j, at);
  const h = j[at];
  return { x: w.x + (h.x - w.x) * GLOVE.along, y: w.y + (h.y - w.y) * GLOVE.along };
}

/**
 * Two-bone IK target: keeps a hand or foot on a fixed world point (hands on
 * the floor in a push-up, on the bar in a pulldown, the back foot in a lunge)
 * whatever the rest of the body does. `bend` picks which way the middle joint
 * folds: +1 bends it forward (+x), -1 backward.
 */
export type IkTarget = {
  limb: "armNear" | "armFar" | "legNear" | "legFar";
  target: Vec;
  bend: 1 | -1;
  /** Absolute angle for the hand/foot segment once placed. */
  end?: number;
};

export type Exercise = {
  id: string;
  name: string;
  /** Which part of the library the exercise files under (the top filter row). */
  discipline: Discipline;
  equipment: string;
  primary: MuscleId[];
  secondary: MuscleId[];
  /** Seconds for one full rep (one loop). */
  tempo: number;
  anchor: JointName;
  anchorAt: Vec;
  props?: Prop[];
  /** SVG viewBox for framing; defaults to a standing frame. */
  viewBox?: [number, number, number, number];
  cues: string[];
  frames: Keyframe[];
  ik?: IkTarget[];
};

export const GROUND_Y = 180;
export const DEFAULT_VIEWBOX: [number, number, number, number] = [-100, -10, 200, 200];

/** Where a back-racked bar sits: on the upper traps, just behind the neck. */
export function upperBack(j: Joints, pose: Pose): Vec {
  const back = { x: -Math.cos(rad(pose.torso)), y: -Math.sin(rad(pose.torso)) };
  const up = torsoDir(pose.torso);
  return {
    x: j.neck.x + back.x * 13 - up.x * 4,
    y: j.neck.y + back.y * 13 - up.y * 4,
  };
}

const deg = (r: number) => (r * 180) / Math.PI;

/**
 * Angles (in this file's convention) for a two-bone chain from `root` that
 * puts its end on `target`. Out-of-reach targets straighten the chain toward
 * the target rather than failing.
 */
export function twoBone(root: Vec, target: Vec, a: number, b: number, bend: 1 | -1) {
  const dx = target.x - root.x;
  const dy = target.y - root.y;
  const d = Math.min(Math.max(Math.hypot(dx, dy), Math.abs(a - b) + 1e-3), a + b - 1e-3);
  const base = Math.atan2(dx, dy); // angle from straight down, + toward +x
  const offset = Math.acos((a * a + d * d - b * b) / (2 * a * d));
  const upper = base + bend * offset;
  const mid = { x: root.x + Math.sin(upper) * a, y: root.y + Math.cos(upper) * a };
  const lower = Math.atan2(target.x - mid.x, target.y - mid.y);
  return { upper: deg(upper), lower: deg(lower) };
}

/** Fully solved figure for an exercise at a loop phase. */
export function figureAt(ex: Exercise, phase: number) {
  let pose = poseAt(ex.frames, phase);
  const at = { x: ex.anchorAt.x + (pose.offset?.x ?? 0), y: ex.anchorAt.y + (pose.offset?.y ?? 0) };
  let joints = anchorJoints(solve(pose), ex.anchor, at);

  if (ex.ik?.length) {
    pose = { ...pose };
    for (const ik of ex.ik) {
      const isArm = ik.limb.startsWith("arm");
      const root = isArm ? joints.shoulder : joints.pelvis;
      const [a, b] = isArm ? [LENGTH.upperArm, LENGTH.forearm] : [LENGTH.thigh, LENGTH.shin];
      const { upper, lower } = twoBone(root, ik.target, a, b, ik.bend);
      const prev = pose[ik.limb] ?? pose[isArm ? "armNear" : "legNear"];
      pose[ik.limb] = { upper, lower, end: ik.end ?? prev.end };
    }
    joints = anchorJoints(solve(pose), ex.anchor, at);
  }
  return { pose, joints };
}
