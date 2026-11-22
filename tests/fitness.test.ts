import { test } from "node:test";
import assert from "node:assert/strict";

import {
  DISCIPLINES,
  GLOVE,
  GROUND_Y,
  LENGTH,
  MUSCLE_LABEL,
  anchorJoints,
  figureAt,
  gloveAt,
  poseAt,
  racketAt,
  solve,
  twoBone,
  type Pose,
} from "../lib/fitness/figure";
import { EXERCISES } from "../lib/fitness/exercises";

const STAND: Pose = {
  torso: 0,
  armNear: { upper: 0, lower: 0, end: 0 },
  legNear: { upper: 0, lower: 0, end: 90 },
};
const close = (a: number, b: number, eps = 1e-6) => Math.abs(a - b) < eps;
const dist = (a: { x: number; y: number }, b: { x: number; y: number }) => Math.hypot(a.x - b.x, a.y - b.y);

test("standing pose: segments stack vertically with their lengths", () => {
  const j = solve(STAND);
  assert.ok(close(j.neck.y, -LENGTH.torso));
  assert.ok(close(j.kneeNear.y, LENGTH.thigh));
  assert.ok(close(j.ankleNear.y, LENGTH.thigh + LENGTH.shin));
  // Foot points forward (+x) at 90°.
  assert.ok(close(j.toeNear.x, LENGTH.foot) && close(j.toeNear.y, j.ankleNear.y));
  assert.ok(close(j.wristNear.y, j.shoulder.y + LENGTH.upperArm + LENGTH.forearm));
});

test("anchoring pins the chosen joint", () => {
  const j = anchorJoints(solve(STAND), "ankleNear", { x: 10, y: GROUND_Y });
  assert.ok(close(j.ankleNear.x, 10) && close(j.ankleNear.y, GROUND_Y));
});

test("the loop is seamless: phase 1 equals phase 0", () => {
  for (const ex of EXERCISES) {
    const a = poseAt(ex.frames, 0);
    const b = poseAt(ex.frames, 0.999999);
    assert.ok(Math.abs(a.torso - b.torso) < 1e-3, ex.id);
    assert.ok(Math.abs(a.armNear.upper - b.armNear.upper) < 1e-3, ex.id);
  }
});

test("two-bone IK reaches a reachable target and keeps bone lengths", () => {
  const root = { x: 0, y: 0 };
  for (const target of [{ x: 20, y: 30 }, { x: -25, y: 10 }, { x: 0, y: 50 }]) {
    for (const bend of [1, -1] as const) {
      const { upper, lower } = twoBone(root, target, 30, 26, bend);
      const r = Math.PI / 180;
      const mid = { x: Math.sin(upper * r) * 30, y: Math.cos(upper * r) * 30 };
      const end = { x: mid.x + Math.sin(lower * r) * 26, y: mid.y + Math.cos(lower * r) * 26 };
      assert.ok(dist(end, target) < 1e-6, `${JSON.stringify(target)} bend ${bend}`);
    }
  }
});

test("every exercise is well-formed", () => {
  const ids = new Set<string>();
  for (const ex of EXERCISES) {
    assert.ok(!ids.has(ex.id), `duplicate id ${ex.id}`);
    ids.add(ex.id);
    assert.ok(ex.primary.length > 0, `${ex.id}: needs a primary muscle`);
    for (const m of [...ex.primary, ...ex.secondary]) assert.ok(m in MUSCLE_LABEL, `${ex.id}: unknown muscle ${m}`);
    assert.ok(ex.frames.length >= 1 && ex.frames[0].at === 0, `${ex.id}: first keyframe at 0`);
    for (let i = 1; i < ex.frames.length; i++) {
      assert.ok(ex.frames[i].at > ex.frames[i - 1].at && ex.frames[i].at < 1, `${ex.id}: keyframes sorted in [0,1)`);
    }
    assert.ok(ex.tempo > 0.5 && ex.tempo < 10, `${ex.id}: tempo`);
    assert.ok(ex.cues.length > 0, `${ex.id}: cues`);
  }
});

test("nobody sinks through the floor, and IK hands/feet stay planted", () => {
  for (const ex of EXERCISES) {
    for (let k = 0; k < 40; k++) {
      const { joints } = figureAt(ex, k / 40);
      for (const [name, p] of Object.entries(joints)) {
        assert.ok(p.y <= GROUND_Y + 6, `${ex.id} @${k / 40}: ${name} below floor (${p.y.toFixed(1)})`);
      }
      for (const ik of ex.ik ?? []) {
        const end = ik.limb === "armNear" ? joints.wristNear
          : ik.limb === "armFar" ? joints.wristFar
          : ik.limb === "legNear" ? joints.ankleNear : joints.ankleFar;
        assert.ok(dist(end, ik.target) < 2, `${ex.id}: ${ik.limb} drifted ${dist(end, ik.target).toFixed(1)} from its target`);
      }
    }
  }
});

test("every exercise files under a known discipline, and every discipline has exercises", () => {
  for (const ex of EXERCISES) assert.ok(DISCIPLINES.includes(ex.discipline), `${ex.id}: discipline ${ex.discipline}`);
  for (const d of DISCIPLINES) assert.ok(EXERCISES.some((ex) => ex.discipline === d), `no ${d} exercises`);
});

test("rackets and gloves are held in a hand and follow it", () => {
  for (const ex of EXERCISES) {
    for (const p of ex.props ?? []) {
      if (p.kind !== "racket" && p.kind !== "glove") continue;
      assert.ok(p.at === "handNear" || p.at === "handFar", `${ex.id}: ${p.kind} at ${p.at}`);
      for (let k = 0; k < 8; k++) {
        const { joints } = figureAt(ex, k / 8);
        const hand = joints[p.at];
        if (p.kind === "racket") {
          const r = racketAt(joints, p.at);
          assert.ok(dist(r.grip, hand) < 1e-9, `${ex.id}: racket grip off the hand`);
          // Head centre lies on the wrist→hand line, handle + head radius beyond the grip.
          assert.ok(Math.abs(dist(r.head, hand) - 33) < 1e-6, `${ex.id}: racket length`);
        } else {
          assert.ok(dist(gloveAt(joints, p.at), hand) < LENGTH.hand * (1 - GLOVE.along) + 1e-9, `${ex.id}: glove off the fist`);
        }
      }
    }
  }
  // Every boxing exercise gloves both fists; every tennis exercise holds a racket.
  for (const ex of EXERCISES) {
    const kinds = (ex.props ?? []).map((p) => p.kind);
    if (ex.discipline === "boxing" && ex.equipment.startsWith("Gloves")) assert.equal(kinds.filter((k) => k === "glove").length, 2, ex.id);
    if (ex.discipline === "tennis") assert.ok(kinds.includes("racket"), ex.id);
  }
});

test("a pose offset moves the whole figure but not its IK targets", () => {
  const ex = EXERCISES.find((e) => e.id === "push-up")!;
  const lifted = { ...ex, frames: ex.frames.map((f) => ({ ...f, pose: { ...f.pose, offset: { x: 0, y: -10 } } })) };
  const a = figureAt(ex, 0.3).joints;
  const b = figureAt(lifted, 0.3).joints;
  assert.ok(close(b.toeNear.y, a.toeNear.y - 10, 1e-9));
  assert.ok(dist(b.wristNear, ex.ik![0].target) < 1e-6, "IK hand still on its target");
});
