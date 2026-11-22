// swift-tools-version: 5.9
import PackageDescription

// Kokka exercise-figure engine: a pure, Foundation-only port of `lib/fitness/figure.ts` (the reference
// engine shared with the web dashboard; contract in `fitness/README.md`). Models for
// `fitness/exercises.json`, forward kinematics, anchoring, keyframe easing, two-bone IK and muscle
// capsule geometry. No SwiftUI here: the iOS app draws the solved figure in `StrandiOS/App/Fitness`.
let package = Package(
    name: "KokkaFitness",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "KokkaFitness", targets: ["KokkaFitness"]),
    ],
    targets: [
        .target(name: "KokkaFitness"),
        .testTarget(name: "KokkaFitnessTests", dependencies: ["KokkaFitness"]),
    ]
)
