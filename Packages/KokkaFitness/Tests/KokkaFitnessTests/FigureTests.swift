import XCTest
@testable import KokkaFitness

/// Engine checks mirroring tests/fitness.test.ts, plus parity with the TypeScript reference engine.
final class FigureTests: XCTestCase {
    private func dist(_ a: Vec, _ b: Vec) -> Double { hypot(a.x - b.x, a.y - b.y) }

    private let standing = Pose(torso: 0, armNear: Limb(upper: 0, lower: 0, end: 0),
                                legNear: Limb(upper: 0, lower: 0, end: 90))

    func testStandingForwardKinematicsLengths() {
        let j = Figure.solve(standing)
        XCTAssertEqual(j.pelvis, Vec(x: 0, y: 0))
        XCTAssertEqual(j.neck.y, -52, accuracy: 1e-9)
        XCTAssertEqual(j.shoulder.y, -47, accuracy: 1e-9)
        XCTAssertEqual(j.headCenter.y, -69, accuracy: 1e-9)
        XCTAssertEqual(dist(j.shoulder, j.elbowNear), 30, accuracy: 1e-9)
        XCTAssertEqual(dist(j.elbowNear, j.wristNear), 26, accuracy: 1e-9)
        XCTAssertEqual(dist(j.wristNear, j.handNear), 7, accuracy: 1e-9)
        XCTAssertEqual(dist(j.pelvis, j.kneeNear), 44, accuracy: 1e-9)
        XCTAssertEqual(dist(j.kneeNear, j.ankleNear), 42, accuracy: 1e-9)
        XCTAssertEqual(dist(j.ankleNear, j.toeNear), 14, accuracy: 1e-9)
        XCTAssertEqual(j.ankleNear.y, 86, accuracy: 1e-9)
        XCTAssertEqual(j.toeNear.x, 14, accuracy: 1e-9)
        // Far limbs default to the near ones.
        XCTAssertEqual(j.kneeFar, j.kneeNear)
        XCTAssertEqual(j.handFar, j.handNear)
    }

    func testAnchoringPlacesAnchorAndPreservesShape() {
        let raw = Figure.solve(standing)
        let at = Vec(x: -5, y: 180)
        let j = Figure.anchorJoints(raw, anchor: .ankleNear, at: at)
        XCTAssertEqual(j.ankleNear.x, at.x, accuracy: 1e-9)
        XCTAssertEqual(j.ankleNear.y, at.y, accuracy: 1e-9)
        XCTAssertEqual(j.pelvis.y, 94, accuracy: 1e-9)
        XCTAssertEqual(dist(j.pelvis, j.neck), 52, accuracy: 1e-9)
    }

    func testEase() {
        XCTAssertEqual(Figure.ease(0), 0, accuracy: 1e-12)
        XCTAssertEqual(Figure.ease(0.5), 0.5, accuracy: 1e-12)
        XCTAssertEqual(Figure.ease(1), 1, accuracy: 1e-12)
    }

    func testLoopIsSeamless() {
        let a = Pose(torso: 0, armNear: Limb(upper: 0, lower: 0, end: 0), legNear: Limb(upper: 0, lower: 0, end: 90))
        let b = Pose(torso: 40, head: 10, armNear: Limb(upper: 60, lower: 100, end: 100),
                     legNear: Limb(upper: 80, lower: -30, end: 90))
        let frames = [Keyframe(at: 0.1, pose: a), Keyframe(at: 0.6, pose: b)]
        let start = Figure.poseAt(frames, phase: 0)
        let wrap = Figure.poseAt(frames, phase: 0.999999)
        XCTAssertEqual(start.torso, wrap.torso, accuracy: 1e-3)
        XCTAssertEqual(start.armNear.lower, wrap.armNear.lower, accuracy: 1e-3)
        XCTAssertEqual(Figure.poseAt(frames, phase: 0.1).torso, 0, accuracy: 1e-9)
        XCTAssertEqual(Figure.poseAt(frames, phase: 0.6).torso, 40, accuracy: 1e-9)
        XCTAssertEqual(Figure.poseAt(frames, phase: -0.4).torso, 40, accuracy: 1e-9)
    }

    func testTwoBoneReachesTargetBothBends() {
        let root = Vec(x: 3, y: -4)
        for target in [Vec(x: 30, y: 25), Vec(x: -20, y: 40), Vec(x: 10, y: -30)] {
            for bend in [1, -1] {
                let s = Figure.twoBone(root: root, target: target, a: 30, b: 26, bend: bend)
                let mid = Figure.add(root, Figure.limbDir(s.upper), 30)
                let end = Figure.add(mid, Figure.limbDir(s.lower), 26)
                XCTAssertEqual(dist(end, target), 0, accuracy: 1e-6, "bend \(bend) target \(target)")
            }
            // The two bend directions put the middle joint on opposite sides of the root→target line.
            let p = Figure.twoBone(root: root, target: target, a: 30, b: 26, bend: 1)
            let m = Figure.twoBone(root: root, target: target, a: 30, b: 26, bend: -1)
            XCTAssertGreaterThan(p.upper, m.upper)
        }
        // Out of reach: straightens toward the target instead of failing.
        let far = Figure.twoBone(root: .init(x: 0, y: 0), target: .init(x: 0, y: 500), a: 30, b: 26, bend: 1)
        XCTAssertEqual(far.upper, 0, accuracy: 1)
        XCTAssertEqual(far.lower, 0, accuracy: 1)
    }

    func testPropDecodingRoundTrip() throws {
        let json = #"""
        [{"kind":"barbell","at":"upperBack"},{"kind":"bench","x":-62,"y":136,"w":92,"h":8},
         {"kind":"cable","from":{"x":32,"y":-2},"to":"handNear"},{"kind":"bar","x":4,"y":-14}]
        """#
        let props = try JSONDecoder().decode([Prop].self, from: Data(json.utf8))
        XCTAssertEqual(props[0], .barbell(at: .upperBack))
        XCTAssertTrue(props[0].isBehindBody)
        XCTAssertEqual(props[1], .bench(x: -62, y: 136, w: 92, h: 8, angle: nil))
        XCTAssertEqual(props[2], .cable(from: Vec(x: 32, y: -2), to: .handNear))
        let again = try JSONDecoder().decode([Prop].self, from: JSONEncoder().encode(props))
        XCTAssertEqual(again, props)

        let held = try JSONDecoder().decode([Prop].self, from: Data(#"[{"kind":"racket","at":"handNear"},{"kind":"glove","at":"handFar"}]"#.utf8))
        XCTAssertEqual(held, [.racket(at: .handNear), .glove(at: .handFar)])
        XCTAssertFalse(held[0].isBehindBody)
        XCTAssertFalse(held[0].isFarHand)
        XCTAssertTrue(held[1].isFarHand)
        XCTAssertEqual(try JSONDecoder().decode([Prop].self, from: JSONEncoder().encode(held)), held)
    }

    func testOffsetShiftsTheFigureAndBlends() {
        let a = Pose(torso: 0, armNear: Limb(upper: 0, lower: 0, end: 0), legNear: Limb(upper: 0, lower: 0, end: 90))
        var b = a
        b.offset = Vec(x: 4, y: -20)
        let mid = Figure.lerpPose(a, b, 0.5)
        XCTAssertEqual(mid.offset?.x ?? .nan, 2, accuracy: 1e-12)
        XCTAssertEqual(mid.offset?.y ?? .nan, -10, accuracy: 1e-12)
    }
}
