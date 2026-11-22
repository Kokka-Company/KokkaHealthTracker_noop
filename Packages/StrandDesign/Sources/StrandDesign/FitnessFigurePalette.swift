import SwiftUI

/// Fixed colours of the Kokka exercise-figure stage (fitness/README.md, "Colours"). Deliberately NOT
/// light/dark adaptive: the figure always renders on the midnight stage, the same on web and iPhone,
/// so the muscle highlight keeps its contrast against the body whatever the app theme is.
public enum FitnessFigurePalette {
    public static let stage = Color(hex: "#191970")
    public static let bodyNear = Color(hex: "#4646A8")
    public static let bodyFar = Color(hex: "#2E2E88")
    public static let primaryMuscle = Color(hex: "#81CCFB")
    public static let secondaryMuscle = Color(hex: "#81CCFB").opacity(0.42)
    public static let steel = Color(hex: "#AEB6C6")
    public static let steelDark = Color(hex: "#7C86A0")
    public static let floor = Color(hex: "#81CCFB").opacity(0.22)
    /// Opacity applied to the far-side muscle highlights.
    public static let farMuscleOpacity: Double = 0.55
}
