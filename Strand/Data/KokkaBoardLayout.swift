import Foundation

/// One card on the Kokka Today board. The raw values are the persisted ids, so they must stay stable:
/// renaming a case is a migration (an unknown id is silently dropped on decode).
enum KokkaBoardCard: String, CaseIterable, Identifiable, Equatable {
    case scores
    case liveHeartRate
    case workoutPlan
    case hrv
    case bloodOxygen
    case restingHeartRate
    case steps
    case calories
    case timeAsleep
    case healthAlerts
    case respiratoryRate
    case skinTemp
    case sleepDebt
    case bedtimeConsistency
    case trends
    case training

    var id: String { rawValue }

    /// The board's out-of-the-box order (top to bottom). Covers every case; pinned by a unit test.
    static let defaultOrder: [KokkaBoardCard] = [
        .scores, .liveHeartRate, .workoutPlan, .hrv, .bloodOxygen, .restingHeartRate, .steps, .calories,
        .timeAsleep, .healthAlerts, .respiratoryRate, .skinTemp, .sleepDebt, .bedtimeConsistency, .trends, .training,
    ]

    /// Whether the card is a compact metric tile that may share a row with a neighbouring tile.
    var isCompact: Bool {
        switch self {
        case .scores, .liveHeartRate, .workoutPlan, .healthAlerts, .trends, .training: return false
        case .hrv, .bloodOxygen, .restingHeartRate, .steps, .calories, .timeAsleep,
             .respiratoryRate, .skinTemp, .sleepDebt, .bedtimeConsistency: return true
        }
    }

    /// The editor's display name for the card.
    var title: String {
        switch self {
        case .scores: return String(localized: "Battery, Sleep & Effort")
        case .liveHeartRate: return String(localized: "Live heart rate")
        case .workoutPlan: return String(localized: "Workout plan")
        case .hrv: return "HRV"
        case .bloodOxygen: return String(localized: "Blood Oxygen")
        case .restingHeartRate: return String(localized: "Resting heart rate")
        case .steps: return String(localized: "Steps")
        case .calories: return String(localized: "Calorie estimate")
        case .timeAsleep: return String(localized: "Time asleep")
        case .healthAlerts: return String(localized: "Health alerts")
        case .respiratoryRate: return String(localized: "Respiratory rate")
        case .skinTemp: return String(localized: "Skin temperature")
        case .sleepDebt: return String(localized: "Sleep debt")
        case .bedtimeConsistency: return String(localized: "Bedtime consistency")
        case .trends: return String(localized: "Recent trends")
        case .training: return String(localized: "This week's training")
        }
    }

    /// The SF Symbol shown for the card in the editor and on its tile.
    var icon: String {
        switch self {
        case .scores: return "circle.circle"
        case .liveHeartRate: return "heart.fill"
        case .workoutPlan: return "figure.strengthtraining.traditional"
        case .hrv: return "waveform.path.ecg"
        case .bloodOxygen: return "drop.fill"
        case .restingHeartRate: return "heart.circle.fill"
        case .steps: return "figure.walk"
        case .calories: return "flame.fill"
        case .timeAsleep: return "moon.zzz.fill"
        case .healthAlerts: return "cross.case.fill"
        case .respiratoryRate: return "lungs.fill"
        case .skinTemp: return "thermometer.medium"
        case .sleepDebt: return "bed.double.fill"
        case .bedtimeConsistency: return "clock.fill"
        case .trends: return "chart.line.uptrend.xyaxis"
        case .training: return "figure.run"
        }
    }
}

/// A hero ring's traffic-light band. The view maps it to the status colour tokens.
enum KokkaScoreBand: Equatable {
    case good, moderate, poor

    /// The spoken word for the band, so colour is never the only signal.
    var spokenLabel: String {
        switch self {
        case .good: return String(localized: "good")
        case .moderate: return String(localized: "moderate")
        case .poor: return String(localized: "low")
        }
    }
}

/// One rendered row of the board: a full-width card, or up to two compact tiles side by side.
enum KokkaBoardRow: Equatable, Identifiable {
    case full(KokkaBoardCard)
    case pair(KokkaBoardCard, KokkaBoardCard?)

    var id: String {
        switch self {
        case .full(let c): return c.rawValue
        case .pair(let a, let b): return a.rawValue + "+" + (b?.rawValue ?? "")
        }
    }
}

/// Pure persistence + layout logic for the Kokka Today board. Order and hidden set are stored as
/// comma-separated `KokkaBoardCard` raw values under the two keys below.
enum KokkaBoardLayout {
    /// AppStorage key for the board master switch (true = the board is the Today tab root).
    static let enabledKey = "kokka.boardEnabled"
    /// AppStorage key for the full card order, comma-separated raw values.
    static let orderKey = "kokka.board.order"
    /// AppStorage key for the hidden cards, comma-separated raw values.
    static let hiddenKey = "kokka.board.hidden"

    /// Encode a card list as the stored comma-separated string.
    static func encode(_ cards: [KokkaBoardCard]) -> String {
        cards.map(\.rawValue).joined(separator: ",")
    }

    /// Decode the stored order into the FULL card list: unknown ids and duplicates are dropped, and any
    /// card missing from the saved order (e.g. one added in a later version) is appended in default order.
    /// An empty or unusable string yields `defaultOrder`.
    static func decodeOrder(_ raw: String) -> [KokkaBoardCard] {
        var saved: [KokkaBoardCard] = []
        for card in parse(raw) where !saved.contains(card) { saved.append(card) }
        guard !saved.isEmpty else { return KokkaBoardCard.defaultOrder }
        // Migration: `timeAsleep` was added to fill the slot beside Calories. A layout saved before it,
        // where Calories is directly followed by Health alerts (the earlier default), gets it there
        // rather than at the end, so the two small tiles keep sharing a row.
        if !saved.contains(.timeAsleep), let i = saved.firstIndex(of: .calories),
           i + 1 < saved.count, saved[i + 1] == .healthAlerts {
            saved.insert(.timeAsleep, at: i + 1)
        }
        for card in KokkaBoardCard.defaultOrder where !saved.contains(card) { saved.append(card) }
        for card in KokkaBoardCard.allCases where !saved.contains(card) { saved.append(card) }
        return saved
    }

    /// Decode the stored hidden set; unknown ids are dropped.
    static func decodeHidden(_ raw: String) -> Set<KokkaBoardCard> {
        Set(parse(raw))
    }

    /// The cards to render, in order. Never empty: if every card is hidden, the full order is shown so the
    /// board can't be left blank by a corrupt preference.
    static func visibleCards(orderRaw: String, hiddenRaw: String) -> [KokkaBoardCard] {
        let order = decodeOrder(orderRaw)
        let hidden = decodeHidden(hiddenRaw)
        let visible = order.filter { !hidden.contains($0) }
        return visible.isEmpty ? order : visible
    }

    /// Group the visible cards into rows: full-width cards stand alone, and consecutive compact tiles pair
    /// up two per row (a trailing odd tile gets an empty partner slot).
    static func rows(_ cards: [KokkaBoardCard]) -> [KokkaBoardRow] {
        var rows: [KokkaBoardRow] = []
        var pending: KokkaBoardCard?
        for card in cards {
            if card.isCompact {
                if let first = pending {
                    rows.append(.pair(first, card))
                    pending = nil
                } else {
                    pending = card
                }
            } else {
                if let first = pending { rows.append(.pair(first, nil)); pending = nil }
                rows.append(.full(card))
            }
        }
        if let first = pending { rows.append(.pair(first, nil)) }
        return rows
    }

    /// The selected day's value relative to the mean of the prior `window` days that have a value
    /// (excluding `todayKey` and anything after it). Nil when there is no value or fewer than
    /// `minDays` baseline days, so a thin history never produces a misleading delta.
    static func deltaVsBaseline(value: Double?, history: [(day: String, value: Double)],
                                todayKey: String, window: Int = 30, minDays: Int = 7) -> Double? {
        guard let value else { return nil }
        let prior = history.filter { $0.day < todayKey }.sorted { $0.day < $1.day }.suffix(window)
        guard prior.count >= minDays else { return nil }
        let mean = prior.reduce(0) { $0 + $1.value } / Double(prior.count)
        return value - mean
    }

    /// Traffic-light band for Battery (0–100): ≥67 good, 34–66 moderate, <34 poor. Banded on the
    /// rounded value so the colour always agrees with the number shown. Nil (no value) stays neutral.
    static func batteryBand(_ value: Double?) -> KokkaScoreBand? {
        guard let v = value?.rounded() else { return nil }
        return v >= 67 ? .good : (v >= 34 ? .moderate : .poor)
    }

    /// Traffic-light band for Sleep (0–100): ≥85 good, 70–84 moderate, <70 poor.
    static func sleepBand(_ value: Double?) -> KokkaScoreBand? {
        guard let v = value?.rounded() else { return nil }
        return v >= 85 ? .good : (v >= 70 ? .moderate : .poor)
    }

    /// Traffic-light band for Effort, judged against today's Battery on the 0–100 axis (callers convert
    /// from the 0–21 display scale first): effort ≤ battery good, ≤ battery + 20 moderate, beyond that
    /// poor. Nil when either value is missing, so Effort stays neutral without a Battery to judge by.
    static func effortBand(effort: Double?, battery: Double?) -> KokkaScoreBand? {
        guard let e = effort?.rounded(), let b = battery?.rounded() else { return nil }
        if e <= b { return .good }
        return e <= b + 20 ? .moderate : .poor
    }

    /// Monday 00:00 (local) of the week containing `now` — the start of "this week" for training totals.
    static func weekStart(_ now: Date, calendar: Calendar = .current) -> Date {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
    }

    /// Workout count and total seconds for sessions starting at or after `since`. A missing duration
    /// falls back to the start/end span (never negative).
    static func trainingTotals(_ sessions: [(startTs: Int, endTs: Int, durationS: Double?)],
                               since: Date) -> (count: Int, seconds: Double) {
        let from = Int(since.timeIntervalSince1970)
        let inWeek = sessions.filter { $0.startTs >= from }
        let seconds = inWeek.reduce(0.0) { $0 + ($1.durationS ?? Double(max($1.endTs - $1.startTs, 0))) }
        return (inWeek.count, seconds)
    }

    private static func parse(_ raw: String) -> [KokkaBoardCard] {
        raw.split(separator: ",").compactMap {
            KokkaBoardCard(rawValue: $0.trimmingCharacters(in: .whitespaces))
        }
    }
}
