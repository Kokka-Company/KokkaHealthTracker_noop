import Foundation

/// A 2-D point or direction in figure units. SVG-style axes: x toward the way the figure faces, y down.
public struct Vec: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One limb's three absolute segment angles, in degrees from straight down, positive toward +x.
public struct Limb: Codable, Equatable, Sendable {
    public var upper: Double
    public var lower: Double
    public var end: Double

    public init(upper: Double, lower: Double, end: Double) {
        self.upper = upper
        self.lower = lower
        self.end = end
    }
}

/// A side-view pose. `torso` is measured from straight UP; `head` is relative to the torso.
/// `armFar` / `legFar` default to the near limb when absent. `offset` shifts the whole figure in world
/// units (y down) on top of the exercise's `anchorAt` — a jump, or a burpee's kick-back.
public struct Pose: Codable, Equatable, Sendable {
    public var torso: Double
    public var head: Double?
    public var armNear: Limb
    public var armFar: Limb?
    public var legNear: Limb
    public var legFar: Limb?
    public var offset: Vec?

    public init(torso: Double, head: Double? = nil, armNear: Limb, armFar: Limb? = nil,
                legNear: Limb, legFar: Limb? = nil, offset: Vec? = nil) {
        self.torso = torso
        self.head = head
        self.armNear = armNear
        self.armFar = armFar
        self.legNear = legNear
        self.legFar = legFar
        self.offset = offset
    }

    /// Reads or writes a limb by IK name; reading a missing far limb falls back to the near one.
    public subscript(limb: LimbName) -> Limb {
        get {
            switch limb {
            case .armNear: return armNear
            case .armFar: return armFar ?? armNear
            case .legNear: return legNear
            case .legFar: return legFar ?? legNear
            }
        }
        set {
            switch limb {
            case .armNear: armNear = newValue
            case .armFar: armFar = newValue
            case .legNear: legNear = newValue
            case .legFar: legFar = newValue
            }
        }
    }
}

/// The four IK-addressable limbs.
public enum LimbName: String, Codable, CaseIterable, Sendable {
    case armNear, armFar, legNear, legFar

    /// True for the two arms (IK root = shoulder), false for the legs (IK root = pelvis).
    public var isArm: Bool { self == .armNear || self == .armFar }
}

/// Every named joint the solver produces.
public enum JointName: String, Codable, CaseIterable, Sendable {
    case pelvis, neck, headCenter, shoulder
    case elbowNear, wristNear, handNear
    case elbowFar, wristFar, handFar
    case kneeNear, ankleNear, toeNear
    case kneeFar, ankleFar, toeFar
}

/// The solved joint positions of one frame.
public struct Joints: Equatable, Sendable {
    public var pelvis: Vec
    public var neck: Vec
    public var headCenter: Vec
    public var shoulder: Vec
    public var elbowNear: Vec
    public var wristNear: Vec
    public var handNear: Vec
    public var elbowFar: Vec
    public var wristFar: Vec
    public var handFar: Vec
    public var kneeNear: Vec
    public var ankleNear: Vec
    public var toeNear: Vec
    public var kneeFar: Vec
    public var ankleFar: Vec
    public var toeFar: Vec

    public subscript(name: JointName) -> Vec {
        get {
            switch name {
            case .pelvis: return pelvis
            case .neck: return neck
            case .headCenter: return headCenter
            case .shoulder: return shoulder
            case .elbowNear: return elbowNear
            case .wristNear: return wristNear
            case .handNear: return handNear
            case .elbowFar: return elbowFar
            case .wristFar: return wristFar
            case .handFar: return handFar
            case .kneeNear: return kneeNear
            case .ankleNear: return ankleNear
            case .toeNear: return toeNear
            case .kneeFar: return kneeFar
            case .ankleFar: return ankleFar
            case .toeFar: return toeFar
            }
        }
        set {
            switch name {
            case .pelvis: pelvis = newValue
            case .neck: neck = newValue
            case .headCenter: headCenter = newValue
            case .shoulder: shoulder = newValue
            case .elbowNear: elbowNear = newValue
            case .wristNear: wristNear = newValue
            case .handNear: handNear = newValue
            case .elbowFar: elbowFar = newValue
            case .wristFar: wristFar = newValue
            case .handFar: handFar = newValue
            case .kneeNear: kneeNear = newValue
            case .ankleNear: ankleNear = newValue
            case .toeNear: toeNear = newValue
            case .kneeFar: kneeFar = newValue
            case .ankleFar: ankleFar = newValue
            case .toeFar: toeFar = newValue
            }
        }
    }
}

/// A pose pinned to a loop phase in [0, 1).
public struct Keyframe: Codable, Equatable, Sendable {
    public var at: Double
    public var pose: Pose

    public init(at: Double, pose: Pose) {
        self.at = at
        self.pose = pose
    }
}

/// The muscles the library highlights. Declaration order matches `MUSCLE_LABEL` in `figure.ts`,
/// which is the order the muscle filter lists them in.
public enum MuscleId: String, Codable, CaseIterable, Sendable {
    case chest, frontDelts, rearDelts, traps, lats, lowerBack, abs, obliques, biceps, triceps, forearms
    case glutes, hipFlexors, quads, hamstrings, calves

    /// English display label (same text as the web library).
    public var label: String {
        switch self {
        case .chest: return "Chest"
        case .frontDelts: return "Front delts"
        case .rearDelts: return "Rear delts"
        case .traps: return "Traps"
        case .lats: return "Lats"
        case .lowerBack: return "Lower back"
        case .abs: return "Abs"
        case .obliques: return "Obliques"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .glutes: return "Glutes"
        case .hipFlexors: return "Hip flexors"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .calves: return "Calves"
        }
    }

    /// The training group this muscle files under.
    public var group: MuscleGroup {
        switch self {
        case .chest, .frontDelts, .triceps: return .push
        case .rearDelts, .traps, .lats, .biceps, .forearms: return .pull
        case .lowerBack, .abs, .obliques, .hipFlexors: return .core
        case .glutes, .quads, .hamstrings, .calves: return .legs
        }
    }

    /// True for the muscles that sit on the arm and are redrawn above the near arm.
    public var isArmMuscle: Bool {
        switch self {
        case .frontDelts, .rearDelts, .biceps, .triceps, .forearms: return true
        default: return false
        }
    }
}

/// Push / Pull / Legs / Core.
public enum MuscleGroup: String, Codable, CaseIterable, Sendable {
    case push = "Push"
    case pull = "Pull"
    case legs = "Legs"
    case core = "Core"
}

/// Which part of the library an exercise files under (the top filter row). Decoding is tolerant:
/// a missing or unknown value reads as `.gym`, so an older or newer exercises.json still loads.
public enum Discipline: String, Codable, CaseIterable, Sendable {
    case gym, bodyweight, boxing, tennis

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Discipline(rawValue: raw) ?? .gym
    }

    /// English display label (same text as the web library).
    public var label: String {
        switch self {
        case .gym: return "Gym"
        case .bodyweight: return "Bodyweight"
        case .boxing: return "Boxing"
        case .tennis: return "Tennis"
        }
    }
}

/// The hand a racket or glove is held on.
public enum HandName: String, Codable, Sendable {
    case handNear, handFar

    /// The matching joint.
    public var joint: JointName { self == .handNear ? .handNear : .handFar }
    /// The wrist of the same arm (the start of the hand segment).
    public var wrist: JointName { self == .handNear ? .wristNear : .wristFar }
}

/// Which joint (or derived point) a barbell sits at.
public enum BarbellPlacement: String, Codable, Sendable {
    case handNear, wristNear, upperBack
}

/// Equipment drawn with the figure. Decoded from the `kind`-tagged objects in exercises.json.
public enum Prop: Equatable, Sendable {
    case barbell(at: BarbellPlacement)
    case dumbbell(at: JointName)
    case kettlebell(at: JointName)
    case bench(x: Double, y: Double, w: Double, h: Double, angle: Double?)
    case bar(x: Double, y: Double)
    case cable(from: Vec, to: JointName)
    case box(x: Double, y: Double, w: Double, h: Double)
    /// A tennis racket held in that hand, pointing along the wrist→hand line.
    case racket(at: HandName)
    /// A boxing glove worn on that hand.
    case glove(at: HandName)

    /// Background props are drawn before the body; the rest are hand-held and drawn last.
    public var isBehindBody: Bool {
        switch self {
        case .bench, .box, .bar, .cable: return true
        case .barbell(let at): return at == .upperBack
        case .dumbbell, .kettlebell, .racket, .glove: return false
        }
    }

    /// Held in the far hand: drawn with the far arm, behind the torso (`isFarHandProp` in figure.ts).
    public var isFarHand: Bool {
        switch self {
        case .racket(let at), .glove(let at): return at == .handFar
        default: return false
        }
    }
}

extension Prop: Codable {
    private enum CodingKeys: String, CodingKey { case kind, at, x, y, w, h, angle, from, to }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "barbell": self = .barbell(at: try c.decode(BarbellPlacement.self, forKey: .at))
        case "dumbbell": self = .dumbbell(at: try c.decode(JointName.self, forKey: .at))
        case "kettlebell": self = .kettlebell(at: try c.decode(JointName.self, forKey: .at))
        case "bench":
            self = .bench(x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y),
                          w: try c.decode(Double.self, forKey: .w), h: try c.decode(Double.self, forKey: .h),
                          angle: try c.decodeIfPresent(Double.self, forKey: .angle))
        case "bar": self = .bar(x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y))
        case "cable":
            self = .cable(from: try c.decode(Vec.self, forKey: .from), to: try c.decode(JointName.self, forKey: .to))
        case "box":
            self = .box(x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y),
                        w: try c.decode(Double.self, forKey: .w), h: try c.decode(Double.self, forKey: .h))
        case "racket": self = .racket(at: try c.decode(HandName.self, forKey: .at))
        case "glove": self = .glove(at: try c.decode(HandName.self, forKey: .at))
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown prop kind \(kind)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .barbell(let at):
            try c.encode("barbell", forKey: .kind); try c.encode(at, forKey: .at)
        case .dumbbell(let at):
            try c.encode("dumbbell", forKey: .kind); try c.encode(at, forKey: .at)
        case .kettlebell(let at):
            try c.encode("kettlebell", forKey: .kind); try c.encode(at, forKey: .at)
        case let .bench(x, y, w, h, angle):
            try c.encode("bench", forKey: .kind)
            try c.encode(x, forKey: .x); try c.encode(y, forKey: .y)
            try c.encode(w, forKey: .w); try c.encode(h, forKey: .h)
            try c.encodeIfPresent(angle, forKey: .angle)
        case let .bar(x, y):
            try c.encode("bar", forKey: .kind); try c.encode(x, forKey: .x); try c.encode(y, forKey: .y)
        case let .cable(from, to):
            try c.encode("cable", forKey: .kind); try c.encode(from, forKey: .from); try c.encode(to, forKey: .to)
        case let .box(x, y, w, h):
            try c.encode("box", forKey: .kind)
            try c.encode(x, forKey: .x); try c.encode(y, forKey: .y)
            try c.encode(w, forKey: .w); try c.encode(h, forKey: .h)
        case .racket(let at):
            try c.encode("racket", forKey: .kind); try c.encode(at, forKey: .at)
        case .glove(let at):
            try c.encode("glove", forKey: .kind); try c.encode(at, forKey: .at)
        }
    }
}

/// Two-bone IK target that keeps a hand or foot on a fixed world point. `bend` +1 folds the middle
/// joint forward (+x), -1 backward; `end` is the absolute hand/foot angle once placed.
public struct IkTarget: Codable, Equatable, Sendable {
    public var limb: LimbName
    public var target: Vec
    public var bend: Int
    public var end: Double?

    public init(limb: LimbName, target: Vec, bend: Int, end: Double? = nil) {
        self.limb = limb
        self.target = target
        self.bend = bend
        self.end = end
    }
}

/// One library exercise, decoded from fitness/exercises.json (schema = `Exercise` in figure.ts).
public struct Exercise: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Defaults to `.gym` when the file has no `discipline` (see `init(from:)`).
    public var discipline: Discipline
    public var equipment: String
    public var primary: [MuscleId]
    public var secondary: [MuscleId]
    /// Seconds for one full rep (one loop).
    public var tempo: Double
    public var anchor: JointName
    public var anchorAt: Vec
    public var props: [Prop]?
    /// `[minX, minY, width, height]`; `nil` means `defaultViewBox`.
    public var viewBox: [Double]?
    public var cues: [String]
    public var frames: [Keyframe]
    public var ik: [IkTarget]?

    private enum CodingKeys: String, CodingKey {
        case id, name, discipline, equipment, primary, secondary, tempo, anchor, anchorAt, props, viewBox, cues
        case frames, ik
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        discipline = try c.decodeIfPresent(Discipline.self, forKey: .discipline) ?? .gym
        equipment = try c.decode(String.self, forKey: .equipment)
        primary = try c.decode([MuscleId].self, forKey: .primary)
        secondary = try c.decode([MuscleId].self, forKey: .secondary)
        tempo = try c.decode(Double.self, forKey: .tempo)
        anchor = try c.decode(JointName.self, forKey: .anchor)
        anchorAt = try c.decode(Vec.self, forKey: .anchorAt)
        props = try c.decodeIfPresent([Prop].self, forKey: .props)
        viewBox = try c.decodeIfPresent([Double].self, forKey: .viewBox)
        cues = try c.decode([String].self, forKey: .cues)
        frames = try c.decode([Keyframe].self, forKey: .frames)
        ik = try c.decodeIfPresent([IkTarget].self, forKey: .ik)
    }

    /// The group of the first primary muscle — how the library files the exercise.
    public var group: MuscleGroup { primary.first?.group ?? .core }

    /// The framing rectangle, falling back to the standing frame.
    public var frame: ViewBox {
        if let vb = viewBox, vb.count == 4 { return ViewBox(x: vb[0], y: vb[1], width: vb[2], height: vb[3]) }
        return Figure.defaultViewBox
    }
}

/// An SVG-style viewBox.
public struct ViewBox: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Loading the bundled library file.
public enum ExerciseLibrary {
    /// Decodes the top-level JSON array of exercises.
    public static func decode(_ data: Data) throws -> [Exercise] {
        try JSONDecoder().decode([Exercise].self, from: data)
    }

    /// Reads and decodes the file at `url`.
    public static func load(from url: URL) throws -> [Exercise] {
        try decode(Data(contentsOf: url))
    }
}
