import Foundation

/// A line segment drawn with round caps: a muscle highlight capsule.
public struct Capsule: Equatable, Sendable {
    public var a: Vec
    public var b: Vec
    public var width: Double

    public init(a: Vec, b: Vec, width: Double) {
        self.a = a
        self.b = b
        self.width = width
    }
}

/// The body segment a muscle sits on.
public enum SegmentKey: String, Sendable {
    case torso, upperArm, forearm, thigh, shin
}

/// Where a muscle sits: segment, front (+1) or back (-1) face, and the fraction of the segment it spans
/// (0 = the end nearer the pelvis/shoulder).
public struct MuscleShape: Equatable, Sendable {
    public var seg: SegmentKey
    public var side: Double
    public var from: Double
    public var to: Double
    public var inset: Double
}

/// One fully solved frame.
public struct SolvedFigure: Equatable, Sendable {
    public var pose: Pose
    public var joints: Joints
}

/// The figure engine: a faithful port of `lib/fitness/figure.ts`. Keep the two in step (fitness/README.md).
public enum Figure {
    // MARK: Dimensions

    /// Segment lengths in figure units (the figure is about 175 units tall standing).
    public enum Length {
        public static let torso = 52.0
        public static let neck = 7.0
        public static let headRadius = 10.0
        public static let shoulderDrop = 5.0
        public static let upperArm = 30.0
        public static let forearm = 26.0
        public static let hand = 7.0
        public static let thigh = 44.0
        public static let shin = 42.0
        public static let foot = 14.0
    }

    /// Drawn stroke width of each segment (round caps).
    public enum Width {
        public static let torso = 24.0
        public static let neck = 8.0
        public static let upperArm = 10.0
        public static let forearm = 8.0
        public static let hand = 6.0
        public static let thigh = 15.0
        public static let shin = 11.0
        public static let foot = 6.0
    }

    /// The floor line.
    public static let groundY = 180.0
    /// The standing frame used when an exercise has no `viewBox`.
    public static let defaultViewBox = ViewBox(x: -100, y: -10, width: 200, height: 200)

    // MARK: Directions

    @inline(__always) static func rad(_ deg: Double) -> Double { deg * .pi / 180 }
    @inline(__always) static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Unit vector for an absolute limb angle (0 = down, + = forward).
    public static func limbDir(_ angle: Double) -> Vec {
        Vec(x: sin(rad(angle)), y: cos(rad(angle)))
    }

    /// Unit vector from pelvis to neck for a torso angle (0 = up).
    public static func torsoDir(_ angle: Double) -> Vec {
        Vec(x: sin(rad(angle)), y: -cos(rad(angle)))
    }

    @inline(__always) static func add(_ a: Vec, _ d: Vec, _ len: Double) -> Vec {
        Vec(x: a.x + d.x * len, y: a.y + d.y * len)
    }

    // MARK: Forward kinematics

    /// Forward kinematics with the pelvis at the origin.
    public static func solve(_ pose: Pose) -> Joints {
        let pelvis = Vec(x: 0, y: 0)
        let up = torsoDir(pose.torso)
        let neck = add(pelvis, up, Length.torso)
        let shoulder = add(neck, up, -Length.shoulderDrop)
        let headDir = torsoDir(pose.torso + (pose.head ?? 0))
        let headCenter = add(neck, headDir, Length.neck + Length.headRadius)

        func arm(_ limb: Limb) -> (Vec, Vec, Vec) {
            let elbow = add(shoulder, limbDir(limb.upper), Length.upperArm)
            let wrist = add(elbow, limbDir(limb.lower), Length.forearm)
            let hand = add(wrist, limbDir(limb.end), Length.hand)
            return (elbow, wrist, hand)
        }
        func leg(_ limb: Limb) -> (Vec, Vec, Vec) {
            let knee = add(pelvis, limbDir(limb.upper), Length.thigh)
            let ankle = add(knee, limbDir(limb.lower), Length.shin)
            let toe = add(ankle, limbDir(limb.end), Length.foot)
            return (knee, ankle, toe)
        }

        let an = arm(pose.armNear)
        let af = arm(pose.armFar ?? pose.armNear)
        let ln = leg(pose.legNear)
        let lf = leg(pose.legFar ?? pose.legNear)

        return Joints(pelvis: pelvis, neck: neck, headCenter: headCenter, shoulder: shoulder,
                      elbowNear: an.0, wristNear: an.1, handNear: an.2,
                      elbowFar: af.0, wristFar: af.1, handFar: af.2,
                      kneeNear: ln.0, ankleNear: ln.1, toeNear: ln.2,
                      kneeFar: lf.0, ankleFar: lf.1, toeFar: lf.2)
    }

    /// Translates the solved figure so `anchor` lands on `at`.
    public static func anchorJoints(_ joints: Joints, anchor: JointName, at: Vec) -> Joints {
        let dx = at.x - joints[anchor].x
        let dy = at.y - joints[anchor].y
        var out = joints
        for name in JointName.allCases {
            let p = joints[name]
            out[name] = Vec(x: p.x + dx, y: p.y + dy)
        }
        return out
    }

    // MARK: Interpolation

    @inline(__always) static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    static func lerpLimb(_ a: Limb, _ b: Limb, _ t: Double) -> Limb {
        Limb(upper: lerp(a.upper, b.upper, t), lower: lerp(a.lower, b.lower, t), end: lerp(a.end, b.end, t))
    }

    /// Linear blend of every angle. Missing heads read as 0; missing far limbs as the near limb.
    public static func lerpPose(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        Pose(torso: lerp(a.torso, b.torso, t),
             head: lerp(a.head ?? 0, b.head ?? 0, t),
             armNear: lerpLimb(a.armNear, b.armNear, t),
             armFar: lerpLimb(a.armFar ?? a.armNear, b.armFar ?? b.armNear, t),
             legNear: lerpLimb(a.legNear, b.legNear, t),
             legFar: lerpLimb(a.legFar ?? a.legNear, b.legFar ?? b.legNear, t),
             offset: Vec(x: lerp(a.offset?.x ?? 0, b.offset?.x ?? 0, t), y: lerp(a.offset?.y ?? 0, b.offset?.y ?? 0, t)))
    }

    /// Cosine ease-in-out, so every rep accelerates and settles like a real lift.
    public static func ease(_ t: Double) -> Double { 0.5 - 0.5 * cos(.pi * t) }

    /// Pose at loop phase `phase`. Keyframes are sorted by `at` in [0, 1); the segment from the last
    /// keyframe wraps to the first, so the loop is seamless.
    public static func poseAt(_ frames: [Keyframe], phase: Double) -> Pose {
        if frames.count == 1 { return frames[0].pose }
        let p = (phase.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
        for i in frames.indices {
            let a = frames[i]
            let b = frames[(i + 1) % frames.count]
            let start = a.at
            let end = i + 1 < frames.count ? b.at : 1 + frames[0].at
            let q = (p < start && i == frames.count - 1) ? p + 1 : p
            if q >= start && q < end {
                return lerpPose(a.pose, b.pose, ease((q - start) / (end - start)))
            }
        }
        return frames[0].pose
    }

    // MARK: Muscles

    /// Placement of every muscle (`MUSCLE_SHAPE` in figure.ts).
    public static func shape(_ m: MuscleId) -> MuscleShape {
        switch m {
        case .chest: return MuscleShape(seg: .torso, side: 1, from: 0.6, to: 0.88, inset: 0)
        case .abs: return MuscleShape(seg: .torso, side: 1, from: 0.12, to: 0.55, inset: 0)
        case .obliques: return MuscleShape(seg: .torso, side: 1, from: 0.2, to: 0.54, inset: 0.12)
        case .lats: return MuscleShape(seg: .torso, side: -1, from: 0.42, to: 0.8, inset: 0)
        case .lowerBack: return MuscleShape(seg: .torso, side: -1, from: 0.08, to: 0.38, inset: 0)
        case .traps: return MuscleShape(seg: .torso, side: -1, from: 0.86, to: 1.08, inset: 0)
        case .frontDelts: return MuscleShape(seg: .upperArm, side: 1, from: -0.05, to: 0.28, inset: 0)
        case .rearDelts: return MuscleShape(seg: .upperArm, side: -1, from: -0.05, to: 0.28, inset: 0)
        case .biceps: return MuscleShape(seg: .upperArm, side: 1, from: 0.3, to: 0.85, inset: 0)
        case .triceps: return MuscleShape(seg: .upperArm, side: -1, from: 0.25, to: 0.85, inset: 0)
        case .forearms: return MuscleShape(seg: .forearm, side: 1, from: 0.08, to: 0.6, inset: 0.1)
        case .glutes: return MuscleShape(seg: .thigh, side: -1, from: -0.12, to: 0.2, inset: 0)
        case .hipFlexors: return MuscleShape(seg: .thigh, side: 1, from: -0.08, to: 0.18, inset: 0)
        case .quads: return MuscleShape(seg: .thigh, side: 1, from: 0.22, to: 0.88, inset: 0)
        case .hamstrings: return MuscleShape(seg: .thigh, side: -1, from: 0.25, to: 0.88, inset: 0)
        case .calves: return MuscleShape(seg: .shin, side: -1, from: 0.08, to: 0.55, inset: 0)
        }
    }

    /// The highlight capsule for one muscle on the near or far side, pushed toward the segment's
    /// front or back face.
    public static func muscleCapsule(_ j: Joints, pose: Pose, muscle: MuscleId, near: Bool) -> Capsule {
        let s = shape(muscle)
        let arm = near ? pose.armNear : (pose.armFar ?? pose.armNear)
        let leg = near ? pose.legNear : (pose.legFar ?? pose.legNear)

        let start: Vec, end: Vec, normal: Vec, width: Double
        switch s.seg {
        case .torso:
            start = j.pelvis
            end = j.neck
            normal = Vec(x: cos(rad(pose.torso)), y: sin(rad(pose.torso)))
            width = Width.torso
        case .upperArm:
            start = j.shoulder
            end = near ? j.elbowNear : j.elbowFar
            normal = Vec(x: cos(rad(arm.upper)), y: -sin(rad(arm.upper)))
            width = Width.upperArm
        case .forearm:
            start = near ? j.elbowNear : j.elbowFar
            end = near ? j.wristNear : j.wristFar
            normal = Vec(x: cos(rad(arm.lower)), y: -sin(rad(arm.lower)))
            width = Width.forearm
        case .thigh:
            start = j.pelvis
            end = near ? j.kneeNear : j.kneeFar
            normal = Vec(x: cos(rad(leg.upper)), y: -sin(rad(leg.upper)))
            width = Width.thigh
        case .shin:
            start = near ? j.kneeNear : j.kneeFar
            end = near ? j.ankleNear : j.ankleFar
            normal = Vec(x: cos(rad(leg.lower)), y: -sin(rad(leg.lower)))
            width = Width.shin
        }

        let offset = width * (0.22 - s.inset) * s.side
        func along(_ f: Double) -> Vec {
            Vec(x: start.x + (end.x - start.x) * f + normal.x * offset,
                y: start.y + (end.y - start.y) * f + normal.y * offset)
        }
        return Capsule(a: along(s.from), b: along(s.to), width: width * 0.58)
    }

    // MARK: Props and IK

    /// Where a back-racked bar sits: on the upper traps, just behind the neck.
    public static func upperBack(_ j: Joints, pose: Pose) -> Vec {
        let back = Vec(x: -cos(rad(pose.torso)), y: -sin(rad(pose.torso)))
        let up = torsoDir(pose.torso)
        return Vec(x: j.neck.x + back.x * 13 - up.x * 4, y: j.neck.y + back.y * 13 - up.y * 4)
    }

    /// Racket dimensions (`RACKET` in figure.ts): the handle runs on from the hand along the wrist→hand
    /// line, then the oval head.
    public enum Racket {
        public static let handle = 18.0
        public static let headRadiusAlong = 15.0
        public static let headRadiusAcross = 10.0
    }

    /// Boxing glove (`GLOVE` in figure.ts): a ball centred at this fraction of the wrist→hand segment.
    public enum Glove {
        public static let radius = 8.5
        public static let along = 0.9
    }

    /// A held racket: `grip` is the hand, `throat` where the handle meets the head, `head` the centre
    /// of the oval head, `angle` its long axis in degrees (from +x toward +y).
    public struct RacketPlacement: Equatable, Sendable {
        public var grip: Vec
        public var throat: Vec
        public var head: Vec
        public var angle: Double
    }

    /// Where a racket held in `hand` sits (`racketAt` in figure.ts).
    public static func racketAt(_ j: Joints, hand: HandName) -> RacketPlacement {
        let w = j[hand.wrist]
        let h = j[hand.joint]
        let len = hypot(h.x - w.x, h.y - w.y)
        let l = len == 0 ? 1 : len
        let d = Vec(x: (h.x - w.x) / l, y: (h.y - w.y) / l)
        let throat = add(h, d, Racket.handle)
        let head = add(throat, d, Racket.headRadiusAlong)
        return RacketPlacement(grip: h, throat: throat, head: head, angle: deg(atan2(d.y, d.x)))
    }

    /// Centre of a boxing glove worn on `hand` (`gloveAt` in figure.ts).
    public static func gloveAt(_ j: Joints, hand: HandName) -> Vec {
        let w = j[hand.wrist]
        let h = j[hand.joint]
        return Vec(x: w.x + (h.x - w.x) * Glove.along, y: w.y + (h.y - w.y) * Glove.along)
    }

    /// Angles for a two-bone chain from `root` that puts its end on `target`. Out-of-reach targets
    /// straighten the chain toward the target rather than failing.
    public static func twoBone(root: Vec, target: Vec, a: Double, b: Double, bend: Int) -> (upper: Double, lower: Double) {
        let dx = target.x - root.x
        let dy = target.y - root.y
        let d = min(max(hypot(dx, dy), abs(a - b) + 1e-3), a + b - 1e-3)
        let base = atan2(dx, dy)
        let offset = acos((a * a + d * d - b * b) / (2 * a * d))
        let upper = base + Double(bend) * offset
        let mid = Vec(x: root.x + sin(upper) * a, y: root.y + cos(upper) * a)
        let lower = atan2(target.x - mid.x, target.y - mid.y)
        return (deg(upper), deg(lower))
    }

    /// Fully solved figure for an exercise at a loop phase.
    public static func figureAt(_ ex: Exercise, phase: Double) -> SolvedFigure {
        var pose = poseAt(ex.frames, phase: phase)
        let at = Vec(x: ex.anchorAt.x + (pose.offset?.x ?? 0), y: ex.anchorAt.y + (pose.offset?.y ?? 0))
        var joints = anchorJoints(solve(pose), anchor: ex.anchor, at: at)

        if let iks = ex.ik, !iks.isEmpty {
            for ik in iks {
                let isArm = ik.limb.isArm
                let root = isArm ? joints.shoulder : joints.pelvis
                let a = isArm ? Length.upperArm : Length.thigh
                let b = isArm ? Length.forearm : Length.shin
                let solved = twoBone(root: root, target: ik.target, a: a, b: b, bend: ik.bend)
                let prev = pose[ik.limb]
                pose[ik.limb] = Limb(upper: solved.upper, lower: solved.lower, end: ik.end ?? prev.end)
            }
            joints = anchorJoints(solve(pose), anchor: ex.anchor, at: at)
        }
        return SolvedFigure(pose: pose, joints: joints)
    }
}
