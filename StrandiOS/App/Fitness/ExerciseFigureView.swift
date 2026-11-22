import SwiftUI
import KokkaFitness
import StrandDesign

/// One still frame of an exercise figure, drawn with `Canvas` in the order and colours fixed by
/// fitness/README.md (the same as components/fitness/ExerciseFigure.tsx on the web). The viewBox is
/// mapped aspect-fit and the letterbox is filled with the stage colour. Pure render: no animation.
struct ExerciseFigureFrame: View {
    let exercise: Exercise
    let phase: Double

    var body: some View {
        Canvas { context, size in
            ExerciseFigureRenderer.draw(exercise, phase: phase, in: &context, size: size)
        }
        .accessibilityHidden(true)
    }
}

/// The looping figure. Advances continuously at the exercise's `tempo`; pauses while off-screen or
/// when the app is not active, and starts on a still frame with a play button under Reduce Motion.
struct ExerciseFigureView: View {
    let exercise: Exercise
    /// Shows the play/pause control (a small figure in a list card can hide it).
    var showsControl: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// `nil` until the wearer taps play/pause; until then Reduce Motion decides.
    @State private var userPlaying: Bool?
    @State private var visible = false
    /// Phase held while stopped, and the phase the running clock starts from.
    @State private var heldPhase = 0.25
    @State private var runStart = Date()

    private var playing: Bool { userPlaying ?? !reduceMotion }
    private var running: Bool { playing && visible && scenePhase == .active }

    private func phase(at date: Date) -> Double {
        let p = heldPhase + date.timeIntervalSince(runStart) / max(exercise.tempo, 0.1)
        return p - floor(p)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !running)) { timeline in
            ExerciseFigureFrame(exercise: exercise, phase: running ? phase(at: timeline.date) : heldPhase)
        }
        .background(FitnessFigurePalette.stage)
        .overlay(alignment: .bottomTrailing) {
            if showsControl {
                Button {
                    userPlaying = !playing
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(StrandFont.caption)
                        .foregroundStyle(FitnessFigurePalette.primaryMuscle)
                        .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                        .background(Circle().fill(FitnessFigurePalette.stage.opacity(0.7)))
                }
                .buttonStyle(.plain)
                .padding(8)
                .accessibilityLabel(playing ? Text("Pause \(exercise.name) animation")
                                            : Text("Play \(exercise.name) animation"))
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: running) { _, nowRunning in
            if nowRunning {
                runStart = Date()
            } else {
                heldPhase = phase(at: Date())
            }
        }
    }
}

/// Canvas drawing for one solved frame, in figure units under an aspect-fit viewBox transform.
enum ExerciseFigureRenderer {
    typealias P = FitnessFigurePalette

    static func draw(_ ex: Exercise, phase: Double, in context: inout GraphicsContext, size: CGSize) {
        // Letterbox and stage: the whole canvas is the stage colour.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(P.stage))

        let vb = ex.frame
        guard vb.width > 0, vb.height > 0, size.width > 0, size.height > 0 else { return }
        let scale = min(size.width / vb.width, size.height / vb.height)
        var g = context
        g.translateBy(x: (size.width - vb.width * scale) / 2 - vb.x * scale,
                      y: (size.height - vb.height * scale) / 2 - vb.y * scale)
        g.scaleBy(x: scale, y: scale)
        g.clip(to: Path(CGRect(x: vb.x, y: vb.y, width: vb.width, height: vb.height)))

        let solved = Figure.figureAt(ex, phase: phase)
        let j = solved.joints
        let pose = solved.pose
        let props = ex.props ?? []

        // Floor.
        seg(&g, Vec(x: vb.x, y: Figure.groundY + 3), Vec(x: vb.x + vb.width, y: Figure.groundY + 3), 2, P.floor, cap: .butt)

        // Background props.
        for prop in props where prop.isBehindBody { drawProp(prop, j: j, pose: pose, in: &g) }

        // Far leg + far arm, then far muscles at reduced strength.
        let W = Figure.Width.self
        seg(&g, j.pelvis, j.kneeFar, W.thigh, P.bodyFar)
        seg(&g, j.kneeFar, j.ankleFar, W.shin, P.bodyFar)
        seg(&g, j.ankleFar, j.toeFar, W.foot, P.bodyFar)
        seg(&g, j.shoulder, j.elbowFar, W.upperArm, P.bodyFar)
        seg(&g, j.elbowFar, j.wristFar, W.forearm, P.bodyFar)
        seg(&g, j.wristFar, j.handFar, W.hand, P.bodyFar)
        var far = g
        far.opacity = P.farMuscleOpacity
        muscles(ex, j: j, pose: pose, near: false, armOnly: false, in: &far)
        // Far-hand rackets and gloves stay with the far arm, behind the torso.
        for prop in props where prop.isFarHand { drawProp(prop, j: j, pose: pose, in: &g) }

        // Torso, neck, head.
        seg(&g, j.pelvis, j.neck, W.torso, P.bodyNear)
        seg(&g, j.neck, j.headCenter, W.neck, P.bodyNear)
        let r = Figure.Length.headRadius
        g.fill(Path(ellipseIn: CGRect(x: j.headCenter.x - r, y: j.headCenter.y - r, width: 2 * r, height: 2 * r)),
               with: .color(P.bodyNear))

        // Near leg, near muscles, near arm, then the arm muscles again on top of the arm.
        seg(&g, j.pelvis, j.kneeNear, W.thigh, P.bodyNear)
        seg(&g, j.kneeNear, j.ankleNear, W.shin, P.bodyNear)
        seg(&g, j.ankleNear, j.toeNear, W.foot, P.bodyNear)
        muscles(ex, j: j, pose: pose, near: true, armOnly: false, in: &g)
        seg(&g, j.shoulder, j.elbowNear, W.upperArm, P.bodyNear)
        seg(&g, j.elbowNear, j.wristNear, W.forearm, P.bodyNear)
        seg(&g, j.wristNear, j.handNear, W.hand, P.bodyNear)
        muscles(ex, j: j, pose: pose, near: true, armOnly: true, in: &g)

        // Hand-held props.
        for prop in props where !prop.isBehindBody && !prop.isFarHand { drawProp(prop, j: j, pose: pose, in: &g) }
    }

    private static func cg(_ v: Vec) -> CGPoint { CGPoint(x: v.x, y: v.y) }

    private static func seg(_ g: inout GraphicsContext, _ a: Vec, _ b: Vec, _ w: Double, _ c: Color,
                            cap: CGLineCap = .round) {
        var path = Path()
        path.move(to: cg(a))
        path.addLine(to: cg(b))
        g.stroke(path, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: cap))
    }

    /// Secondary first, primary on top — the web renderer's order.
    private static func muscles(_ ex: Exercise, j: Joints, pose: Pose, near: Bool, armOnly: Bool,
                                in g: inout GraphicsContext) {
        for (list, colour) in [(ex.secondary, P.secondaryMuscle), (ex.primary, P.primaryMuscle)] {
            for m in list where !armOnly || m.isArmMuscle {
                let c = Figure.muscleCapsule(j, pose: pose, muscle: m, near: near)
                seg(&g, c.a, c.b, c.width, colour)
            }
        }
    }

    private static func circle(_ g: inout GraphicsContext, _ c: Vec, _ r: Double, _ colour: Color) {
        g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(colour))
    }

    private static func drawProp(_ prop: Prop, j: Joints, pose: Pose, in g: inout GraphicsContext) {
        switch prop {
        case .barbell(let at):
            let p: Vec
            switch at {
            case .upperBack: p = Figure.upperBack(j, pose: pose)
            case .handNear: p = j.handNear
            case .wristNear: p = j.wristNear
            }
            circle(&g, p, 16, P.steelDark)
            circle(&g, p, 11, P.steel)
            circle(&g, p, 2.5, P.stage)
        case .dumbbell(let at):
            let p = j[at]
            g.fill(Path(roundedRect: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14), cornerRadius: 3),
                   with: .color(P.steel))
        case .kettlebell(let at):
            let p = j[at]
            circle(&g, Vec(x: p.x, y: p.y + 11), 9, P.steel)
            var handle = Path()
            handle.move(to: CGPoint(x: p.x - 5, y: p.y + 4))
            handle.addQuadCurve(to: CGPoint(x: p.x + 5, y: p.y + 4), control: CGPoint(x: p.x, y: p.y - 6))
            g.stroke(handle, with: .color(P.steel), lineWidth: 3)
        case let .bench(x, y, w, h, angle):
            var b = g
            b.translateBy(x: x, y: y)
            b.rotate(by: .degrees(angle ?? 0))
            b.translateBy(x: -x, y: -y)
            b.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 3), with: .color(P.steelDark))
            let legH = Figure.groundY - y - h
            b.fill(Path(CGRect(x: x + w * 0.15, y: y + h, width: 4, height: legH)), with: .color(P.steelDark))
            b.fill(Path(CGRect(x: x + w * 0.8, y: y + h, width: 4, height: legH)), with: .color(P.steelDark))
        case let .box(x, y, w, h):
            g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 3), with: .color(P.steelDark))
        case let .bar(x, y):
            circle(&g, Vec(x: x, y: y), 3.5, P.steel)
            var rail = g
            rail.opacity = 0.4
            seg(&rail, Vec(x: x - 40, y: y), Vec(x: x + 40, y: y), 2, P.steel, cap: .butt)
        case let .cable(from, to):
            seg(&g, from, j[to], 1.5, P.steel, cap: .butt)
            circle(&g, from, 5, P.steelDark)
        case .racket(let hand):
            let k = Figure.racketAt(j, hand: hand)
            seg(&g, k.grip, k.throat, 3, P.steelDark)
            let rx = Figure.Racket.headRadiusAlong
            let ry = Figure.Racket.headRadiusAcross
            var head = g
            head.translateBy(x: k.head.x, y: k.head.y)
            head.rotate(by: .degrees(k.angle))
            let oval = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
            head.fill(oval, with: .color(P.steel.opacity(0.18)))
            head.stroke(oval, with: .color(P.steel), lineWidth: 2.5)
        case .glove(let hand):
            let c = Figure.gloveAt(j, hand: hand)
            seg(&g, j[hand.wrist], c, 9, P.steelDark)
            circle(&g, c, Figure.Glove.radius, hand == .handNear ? P.steel : P.steelDark)
        }
    }
}
