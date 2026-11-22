import XCTest
@testable import KokkaFitness

/// Checks over the real bundled library, fitness/exercises.json.
final class LibraryTests: XCTestCase {
    static func libraryURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // KokkaFitnessTests
            .appendingPathComponent("../../../../fitness/exercises.json")
            .standardizedFileURL
    }

    static func library() throws -> [Exercise] {
        try ExerciseLibrary.load(from: libraryURL())
    }

    func testAllExercisesDecode() throws {
        let all = try Self.library()
        XCTAssertEqual(all.count, 38)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids are unique")
        for ex in all {
            XCTAssertFalse(ex.primary.isEmpty, ex.id)
            XCTAssertFalse(ex.cues.isEmpty, ex.id)
            XCTAssertFalse(ex.frames.isEmpty, ex.id)
            XCTAssertGreaterThan(ex.tempo, 0, ex.id)
        }
        let groups = Set(all.map(\.group))
        XCTAssertEqual(groups, Set(MuscleGroup.allCases), "every group has at least one exercise")
        XCTAssertEqual(Set(all.map(\.discipline)), Set(Discipline.allCases), "every discipline has exercises")
    }

    func testDisciplinesAndHeldProps() throws {
        let all = try Self.library()
        for ex in all {
            let props = ex.props ?? []
            switch ex.discipline {
            case .boxing:
                XCTAssertEqual(props.filter { if case .glove = $0 { return true } else { return false } }.count, 2, ex.id)
            case .tennis:
                XCTAssertTrue(props.contains(.racket(at: .handNear)), ex.id)
            case .gym, .bodyweight:
                XCTAssertFalse(props.contains { if case .racket = $0 { return true }; if case .glove = $0 { return true }; return false }, ex.id)
            }
        }
        XCTAssertEqual(all.first { $0.id == "push-up" }?.discipline, .bodyweight)
        XCTAssertEqual(all.first { $0.id == "back-squat" }?.discipline, .gym)
    }

    func testDisciplineDecodingIsTolerant() throws {
        let base = #"{"id":"x","name":"X","equipment":"-","primary":["abs"],"secondary":[],"tempo":2,"anchor":"pelvis","anchorAt":{"x":0,"y":0},"cues":["c"],"frames":[{"at":0,"pose":{"torso":0,"armNear":{"upper":0,"lower":0,"end":0},"legNear":{"upper":0,"lower":0,"end":90}}}]"#
        let missing = try ExerciseLibrary.decode(Data("[\(base)}]".utf8))
        XCTAssertEqual(missing[0].discipline, .gym)
        let unknown = try ExerciseLibrary.decode(Data("[\(base),\"discipline\":\"rowing\"}]".utf8))
        XCTAssertEqual(unknown[0].discipline, .gym)
        let boxing = try ExerciseLibrary.decode(Data("[\(base),\"discipline\":\"boxing\"}]".utf8))
        XCTAssertEqual(boxing[0].discipline, .boxing)
    }

    func testNobodyBelowTheFloor() throws {
        for ex in try Self.library() {
            for i in 0..<40 {
                let phase = Double(i) / 40
                let j = Figure.figureAt(ex, phase: phase).joints
                for name in JointName.allCases {
                    XCTAssertLessThanOrEqual(j[name].y, Figure.groundY + 6, "\(ex.id) \(name) @\(phase)")
                }
            }
        }
    }

    func testIkEndsStayOnTarget() throws {
        for ex in try Self.library() {
            guard let iks = ex.ik else { continue }
            for i in 0..<40 {
                let phase = Double(i) / 40
                let j = Figure.figureAt(ex, phase: phase).joints
                for ik in iks {
                    let end: Vec
                    switch ik.limb {
                    case .armNear: end = j.wristNear
                    case .armFar: end = j.wristFar
                    case .legNear: end = j.ankleNear
                    case .legFar: end = j.ankleFar
                    }
                    XCTAssertLessThanOrEqual(hypot(end.x - ik.target.x, end.y - ik.target.y), 2,
                                             "\(ex.id) \(ik.limb) @\(phase)")
                }
            }
        }
    }
}
