"use client";

import { useEffect, useRef, useState } from "react";
import {
  DEFAULT_VIEWBOX,
  GLOVE,
  GROUND_Y,
  RACKET,
  WIDTH,
  figureAt,
  gloveAt,
  isFarHandProp,
  racketAt,
  muscleCapsule,
  type Exercise,
  type Joints,
  type MuscleId,
  type Prop,
  type Pose,
  type Vec,
  upperBack,
} from "@/lib/fitness/figure";

/*
 * Colours. The stage is the midnight ground; the body is a lifted midnight so
 * the brand-light muscle highlight is the brightest thing on it (8.46:1 vs the
 * stage). Secondary muscles are the same light blue at reduced strength.
 */
const STAGE = "#191970";
const BODY_NEAR = "#4646A8";
const BODY_FAR = "#2E2E88";
const PRIMARY = "#81CCFB";
const SECONDARY = "rgb(129 204 251 / 0.42)";
const STEEL = "#AEB6C6";
const STEEL_DARK = "#7C86A0";
const FLOOR = "rgb(129 204 251 / 0.22)";

/**
 * Coordinates are rounded so the server and the browser emit identical SVG:
 * their trig can differ in the last bits, which React reports as a
 * hydration mismatch.
 */
const r = (v: number) => Math.round(v * 100) / 100;

function Seg({ a, b, w, c }: { a: Vec; b: Vec; w: number; c: string }) {
  return <line x1={r(a.x)} y1={r(a.y)} x2={r(b.x)} y2={r(b.y)} stroke={c} strokeWidth={r(w)} strokeLinecap="round" />;
}

function PropShape({ prop, j, pose }: { prop: Prop; j: Joints; pose: Pose }) {
  switch (prop.kind) {
    case "barbell": {
      const raw = prop.at === "upperBack" ? upperBack(j, pose) : j[prop.at];
      const p = { x: r(raw.x), y: r(raw.y) };
      return (
        <g>
          <circle cx={p.x} cy={p.y} r={16} fill={STEEL_DARK} />
          <circle cx={p.x} cy={p.y} r={11} fill={STEEL} />
          <circle cx={p.x} cy={p.y} r={2.5} fill={STAGE} />
        </g>
      );
    }
    case "dumbbell": {
      const p = { x: r(j[prop.at].x), y: r(j[prop.at].y) };
      return <rect x={p.x - 7} y={p.y - 7} width={14} height={14} rx={3} fill={STEEL} />;
    }
    case "kettlebell": {
      const p = { x: r(j[prop.at].x), y: r(j[prop.at].y) };
      return (
        <g>
          <circle cx={p.x} cy={p.y + 11} r={9} fill={STEEL} />
          <path d={`M ${p.x - 5} ${p.y + 4} Q ${p.x} ${p.y - 6} ${p.x + 5} ${p.y + 4}`} stroke={STEEL} strokeWidth={3} fill="none" />
        </g>
      );
    }
    case "bench":
      return (
        <g transform={`rotate(${prop.angle ?? 0} ${prop.x} ${prop.y})`}>
          <rect x={prop.x} y={prop.y} width={prop.w} height={prop.h} rx={3} fill={STEEL_DARK} />
          <rect x={prop.x + prop.w * 0.15} y={prop.y + prop.h} width={4} height={GROUND_Y - prop.y - prop.h} fill={STEEL_DARK} />
          <rect x={prop.x + prop.w * 0.8} y={prop.y + prop.h} width={4} height={GROUND_Y - prop.y - prop.h} fill={STEEL_DARK} />
        </g>
      );
    case "box":
      return <rect x={prop.x} y={prop.y} width={prop.w} height={prop.h} rx={3} fill={STEEL_DARK} />;
    case "bar":
      return (
        <g>
          <circle cx={prop.x} cy={prop.y} r={3.5} fill={STEEL} />
          <line x1={prop.x - 40} y1={prop.y} x2={prop.x + 40} y2={prop.y} stroke={STEEL} strokeWidth={2} opacity={0.4} />
        </g>
      );
    case "cable": {
      const h = { x: r(j[prop.to].x), y: r(j[prop.to].y) };
      return (
        <g>
          <line x1={prop.from.x} y1={prop.from.y} x2={h.x} y2={h.y} stroke={STEEL} strokeWidth={1.5} />
          <circle cx={prop.from.x} cy={prop.from.y} r={5} fill={STEEL_DARK} />
        </g>
      );
    }
    case "racket": {
      const k = racketAt(j, prop.at);
      return (
        <g>
          <line x1={r(k.grip.x)} y1={r(k.grip.y)} x2={r(k.throat.x)} y2={r(k.throat.y)} stroke={STEEL_DARK} strokeWidth={3} strokeLinecap="round" />
          <ellipse
            cx={r(k.head.x)} cy={r(k.head.y)} rx={RACKET.headRadiusAlong} ry={RACKET.headRadiusAcross}
            transform={`rotate(${r(k.angle)} ${r(k.head.x)} ${r(k.head.y)})`}
            fill={STEEL} fillOpacity={0.18} stroke={STEEL} strokeWidth={2.5}
          />
        </g>
      );
    }
    case "glove": {
      const c = gloveAt(j, prop.at);
      const w = prop.at === "handNear" ? j.wristNear : j.wristFar;
      const fill = prop.at === "handNear" ? STEEL : STEEL_DARK;
      return (
        <g>
          <Seg a={w} b={c} w={9} c={STEEL_DARK} />
          <circle cx={r(c.x)} cy={r(c.y)} r={GLOVE.radius} fill={fill} />
        </g>
      );
    }
  }
}

/** One frame of the figure. Pure render — the looping lives in ExerciseFigure. */
export function FigureFrame({ exercise, phase }: { exercise: Exercise; phase: number }) {
  const { pose, joints: j } = figureAt(exercise, phase);
  const vb = exercise.viewBox ?? DEFAULT_VIEWBOX;
  const props = exercise.props ?? [];
  const isBehind = (p: Prop) =>
    p.kind === "bench" || p.kind === "box" || p.kind === "bar" || p.kind === "cable" ||
    (p.kind === "barbell" && p.at === "upperBack");
  const behind = props.filter(isBehind);
  const farHand = props.filter(isFarHandProp);
  const inHand = props.filter((p) => !isBehind(p) && !isFarHandProp(p));

  const highlight = (near: boolean) => {
    const draw = (m: MuscleId, colour: string) => {
      const c = muscleCapsule(j, pose, m, near);
      return <Seg key={`${near}-${m}`} a={c.a} b={c.b} w={c.width} c={colour} />;
    };
    const dim = near ? 1 : 0.55;
    return (
      <g opacity={dim}>
        {exercise.secondary.map((m) => draw(m, SECONDARY))}
        {exercise.primary.map((m) => draw(m, PRIMARY))}
      </g>
    );
  };

  return (
    <svg viewBox={vb.join(" ")} className="block h-full w-full" aria-hidden>
      <rect x={vb[0]} y={vb[1]} width={vb[2]} height={vb[3]} fill={STAGE} />
      <line x1={vb[0]} y1={GROUND_Y + 3} x2={vb[0] + vb[2]} y2={GROUND_Y + 3} stroke={FLOOR} strokeWidth={2} />

      {behind.map((p, i) => (
        <PropShape key={`b${i}`} prop={p} j={j} pose={pose} />
      ))}

      {/* Far side, behind the torso. */}
      <g>
        <Seg a={j.pelvis} b={j.kneeFar} w={WIDTH.thigh} c={BODY_FAR} />
        <Seg a={j.kneeFar} b={j.ankleFar} w={WIDTH.shin} c={BODY_FAR} />
        <Seg a={j.ankleFar} b={j.toeFar} w={WIDTH.foot} c={BODY_FAR} />
        <Seg a={j.shoulder} b={j.elbowFar} w={WIDTH.upperArm} c={BODY_FAR} />
        <Seg a={j.elbowFar} b={j.wristFar} w={WIDTH.forearm} c={BODY_FAR} />
        <Seg a={j.wristFar} b={j.handFar} w={WIDTH.hand} c={BODY_FAR} />
        {highlight(false)}
        {farHand.map((p, i) => (
          <PropShape key={`f${i}`} prop={p} j={j} pose={pose} />
        ))}
      </g>

      {/* Torso, neck, head. */}
      <Seg a={j.pelvis} b={j.neck} w={WIDTH.torso} c={BODY_NEAR} />
      <Seg a={j.neck} b={j.headCenter} w={WIDTH.neck} c={BODY_NEAR} />
      <circle cx={r(j.headCenter.x)} cy={r(j.headCenter.y)} r={10} fill={BODY_NEAR} />

      {/* Near leg, then torso muscles, then near arm on top. */}
      <Seg a={j.pelvis} b={j.kneeNear} w={WIDTH.thigh} c={BODY_NEAR} />
      <Seg a={j.kneeNear} b={j.ankleNear} w={WIDTH.shin} c={BODY_NEAR} />
      <Seg a={j.ankleNear} b={j.toeNear} w={WIDTH.foot} c={BODY_NEAR} />
      {highlight(true)}
      <Seg a={j.shoulder} b={j.elbowNear} w={WIDTH.upperArm} c={BODY_NEAR} />
      <Seg a={j.elbowNear} b={j.wristNear} w={WIDTH.forearm} c={BODY_NEAR} />
      <Seg a={j.wristNear} b={j.handNear} w={WIDTH.hand} c={BODY_NEAR} />
      <ArmMuscles exercise={exercise} j={j} pose={pose} />

      {inHand.map((p, i) => (
        <PropShape key={`h${i}`} prop={p} j={j} pose={pose} />
      ))}
    </svg>
  );
}

/** Arm muscles are redrawn above the near arm, which otherwise covers them. */
function ArmMuscles({ exercise, j, pose }: { exercise: Exercise; j: Joints; pose: ReturnType<typeof figureAt>["pose"] }) {
  const arm: MuscleId[] = ["frontDelts", "rearDelts", "biceps", "triceps", "forearms"];
  const draw = (m: MuscleId, colour: string) => {
    const c = muscleCapsule(j, pose, m, true);
    return <Seg key={m} a={c.a} b={c.b} w={c.width} c={colour} />;
  };
  return (
    <g>
      {exercise.secondary.filter((m) => arm.includes(m)).map((m) => draw(m, SECONDARY))}
      {exercise.primary.filter((m) => arm.includes(m)).map((m) => draw(m, PRIMARY))}
    </g>
  );
}

/**
 * The looping animation. Runs only while on screen, and holds a still frame
 * (with a play button) for people who prefer reduced motion.
 */
export function ExerciseFigure({ exercise, className }: { exercise: Exercise; className?: string }) {
  const ref = useRef<HTMLDivElement>(null);
  const [phase, setPhase] = useState(0.25);
  const [visible, setVisible] = useState(false);
  const [playing, setPlaying] = useState(true);

  useEffect(() => {
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)");
    if (reduce.matches) setPlaying(false);
  }, []);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const io = new IntersectionObserver(([e]) => setVisible(e.isIntersecting), { rootMargin: "100px" });
    io.observe(el);
    return () => io.disconnect();
  }, []);

  useEffect(() => {
    if (!visible || !playing) return;
    let raf = 0;
    let last = performance.now();
    const tick = (now: number) => {
      const dt = (now - last) / 1000;
      last = now;
      setPhase((p) => (p + dt / exercise.tempo) % 1);
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [visible, playing, exercise.tempo]);

  return (
    <div ref={ref} className={`relative flex items-center bg-brand-darker ${className ?? ""}`}>
      <FigureFrame exercise={exercise} phase={phase} />
      <button
        type="button"
        onClick={() => setPlaying((p) => !p)}
        className="absolute bottom-2 right-2 rounded-md bg-brand-darker/70 px-2 py-1 text-[10px] font-semibold uppercase tracking-wider text-brand-light hover:bg-brand-darker"
        aria-label={playing ? `Pause ${exercise.name} animation` : `Play ${exercise.name} animation`}
      >
        {playing ? "Pause" : "Play"}
      </button>
    </div>
  );
}
