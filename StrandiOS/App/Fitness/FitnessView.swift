#if os(iOS)
import SwiftUI
import KokkaFitness
import StrandDesign

/// The bundled exercise library (fitness/exercises.json, shared with the web dashboard), decoded once.
enum FitnessLibrary {
    static let exercises: [Exercise] = {
        guard let url = Bundle.main.url(forResource: "exercises", withExtension: "json"),
              let list = try? ExerciseLibrary.load(from: url) else { return [] }
        return list
    }()
}

/// The group filter: everything, or one of Push / Pull / Legs / Core.
private enum FitnessGroupFilter: Hashable, CaseIterable {
    case all, push, pull, legs, core

    var group: MuscleGroup? {
        switch self {
        case .all: return nil
        case .push: return .push
        case .pull: return .pull
        case .legs: return .legs
        case .core: return .core
        }
    }

    var label: String {
        switch self {
        case .all: return String(localized: "All")
        case .push: return String(localized: "Push")
        case .pull: return String(localized: "Pull")
        case .legs: return String(localized: "Legs")
        case .core: return String(localized: "Core")
        }
    }
}

private extension MuscleGroup {
    var localizedName: String {
        switch self {
        case .push: return FitnessGroupFilter.push.label
        case .pull: return FitnessGroupFilter.pull.label
        case .legs: return FitnessGroupFilter.legs.label
        case .core: return FitnessGroupFilter.core.label
        }
    }
}

/// The discipline filter: everything, or one part of the library.
private enum FitnessDisciplineFilter: Hashable, CaseIterable {
    case all, gym, bodyweight, boxing, tennis

    var discipline: Discipline? {
        switch self {
        case .all: return nil
        case .gym: return .gym
        case .bodyweight: return .bodyweight
        case .boxing: return .boxing
        case .tennis: return .tennis
        }
    }

    var label: String {
        switch self {
        case .all: return String(localized: "All")
        case .gym: return String(localized: "Gym")
        case .bodyweight: return String(localized: "Bodyweight")
        case .boxing: return String(localized: "Boxing")
        case .tennis: return String(localized: "Tennis")
        }
    }
}

private extension Discipline {
    var localizedName: String {
        switch self {
        case .gym: return FitnessDisciplineFilter.gym.label
        case .bodyweight: return FitnessDisciplineFilter.bodyweight.label
        case .boxing: return FitnessDisciplineFilter.boxing.label
        case .tennis: return FitnessDisciplineFilter.tennis.label
        }
    }
}

/// First-hop route from the Fitness tab root, pushed by value so a tab re-tap pops back to the root.
struct FitnessExerciseRoute: Hashable {
    let id: String
}

/// The Fitness tab: an original, code-drawn exercise library with the worked muscles highlighted.
struct FitnessView: View {
    private let exercises = FitnessLibrary.exercises

    @State private var discipline: FitnessDisciplineFilter = .all
    @State private var filter: FitnessGroupFilter = .all
    @State private var muscle: MuscleId?

    private var inDiscipline: [Exercise] {
        exercises.filter { discipline.discipline == nil || $0.discipline == discipline.discipline }
    }

    /// Only muscles that an exercise in the current discipline and group trains as a primary are offered.
    private var muscles: [MuscleId] {
        let trained = Set(inDiscipline.filter { filter.group == nil || $0.group == filter.group }.flatMap(\.primary))
        return MuscleId.allCases.filter { trained.contains($0) }
    }

    private var shown: [Exercise] {
        inDiscipline.filter { ex in
            (filter.group == nil || ex.group == filter.group)
                && (muscle == nil || ex.primary.contains(muscle!) || ex.secondary.contains(muscle!))
        }
    }

    var body: some View {
        ScreenScaffold(title: "Fitness", subtitle: "Exercise library with the worked muscles highlighted", lazy: true) {
            SegmentedPillControl(FitnessDisciplineFilter.allCases, selection: $discipline, fillsAvailableWidth: true) { $0.label }
                .onChange(of: discipline) { _, _ in
                    filter = .all
                    muscle = nil
                }

            SegmentedPillControl(FitnessGroupFilter.allCases, selection: $filter, fillsAvailableWidth: true) { $0.label }
                .onChange(of: filter) { _, _ in muscle = nil }

            muscleChips

            Text("\(shown.count) of \(exercises.count) exercises")
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)

            if exercises.isEmpty {
                StrandCard {
                    Text("The exercise library could not be loaded.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: NoopMetrics.gap)], spacing: NoopMetrics.gap) {
                ForEach(shown) { ex in
                    NavigationLink(value: FitnessExerciseRoute(id: ex.id)) {
                        ExerciseCard(exercise: ex)
                    }
                    .buttonStyle(StrandPressableButtonStyle())
                }
            }
        }
        .navigationDestination(for: FitnessExerciseRoute.self) { route in
            if let ex = exercises.first(where: { $0.id == route.id }) {
                ExerciseDetailView(exercise: ex)
            }
        }
    }

    private var muscleChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(muscles, id: \.self) { m in
                    let selected = muscle == m
                    Button {
                        StrandHaptic.selection.play()
                        muscle = selected ? nil : m
                    } label: {
                        Text(verbatim: m.label)
                            .font(StrandFont.caption)
                            .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(selected ? StrandPalette.accent : StrandPalette.surfaceInset))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Primary muscles emphasised, secondary muscles muted.
private struct MuscleTags: View {
    let exercise: Exercise

    var body: some View {
        FitnessFlowLayout(spacing: 4) {
            ForEach(exercise.primary, id: \.self) { tag($0, primary: true) }
            ForEach(exercise.secondary, id: \.self) { tag($0, primary: false) }
        }
    }

    private func tag(_ m: MuscleId, primary: Bool) -> some View {
        Text(verbatim: m.label)
            .font(StrandFont.caption)
            .fontWeight(primary ? .semibold : .regular)
            .foregroundStyle(primary ? StrandPalette.accent : StrandPalette.textTertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(primary ? StrandPalette.accentMuted : StrandPalette.surfaceInset))
    }
}

private struct CueList: View {
    let cues: [String]
    var font: Font = StrandFont.caption

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(cues, id: \.self) { cue in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(StrandPalette.accent).frame(width: 4, height: 4).accessibilityHidden(true)
                    Text(verbatim: cue).font(font).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }
}

private struct ExerciseCard: View {
    let exercise: Exercise

    var body: some View {
        StrandCard(padding: 0, cornerRadius: NoopMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 0) {
                ExerciseFigureView(exercise: exercise)
                    .aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(exercise.discipline.localizedName) · \(exercise.group.localizedName) · \(exercise.equipment)")
                            .strandOverline()
                        Text(verbatim: exercise.name)
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                    MuscleTags(exercise: exercise)
                    CueList(cues: exercise.cues)
                }
                .padding(NoopMetrics.cardPadding)
            }
            .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
        }
        .multilineTextAlignment(.leading)
    }
}

/// A large looping figure with the full cue list.
struct ExerciseDetailView: View {
    let exercise: Exercise

    var body: some View {
        ScreenScaffold(title: nil) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "\(exercise.discipline.localizedName) · \(exercise.group.localizedName) · \(exercise.equipment)")
                    .strandOverline()
                Text(verbatim: exercise.name)
                    .font(StrandFont.title1)
                    .foregroundStyle(StrandPalette.textPrimary)
            }
            ExerciseFigureView(exercise: exercise)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
            StrandCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Muscles").strandOverline()
                    MuscleTags(exercise: exercise)
                    Text("Cues").strandOverline()
                    CueList(cues: exercise.cues, font: StrandFont.body)
                }
            }
        }
        .navigationTitle(Text(verbatim: exercise.name))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Wraps tags onto as many lines as they need.
private struct FitnessFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
#endif
