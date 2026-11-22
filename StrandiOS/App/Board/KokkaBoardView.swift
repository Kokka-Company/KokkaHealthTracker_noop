#if os(iOS)
import SwiftUI
import StrandDesign
import WhoopStore
import StrandAnalytics
import WhoopProtocol

/// The Kokka Today board: a minimal, editable Today tab root. A fixed top bar (strap connection, edit,
/// profile) sits above a user-ordered list of cards (scores, live heart rate, workout plan, vitals,
/// activity). Every value reads the same sources the Liquid Today uses, so the numbers agree.
///
/// Like the other Today screens, this view does NOT observe `LiveState`: the strap publishes ~1 Hz, so
/// the connection pill and the live heart-rate card are leaf views that own that observation.
struct KokkaBoardView: View {
    /// Switches the shell to the Fitness tab (the workout-plan card's destination).
    let onOpenFitness: () -> Void

    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var profile: ProfileStore
    @EnvironmentObject private var router: NavRouter
    @Environment(\.scrollToTopSignal) private var scrollToTopSignal

    @AppStorage(KokkaBoardLayout.orderKey) private var orderRaw = ""
    @AppStorage(KokkaBoardLayout.hiddenKey) private var hiddenRaw = ""
    @AppStorage(SelfHostedPushSettings.accountEmailKey) private var accountEmail = ""
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    @AppStorage(DayCycleMode.storageKey) private var dayCycleModeRaw = DayCycleMode.sleepOnset.rawValue
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.temperatureKey) private var temperatureRaw = ""

    @State private var data = KokkaBoardData()
    @State private var showSettings = false
    @State private var showEditor = false
    /// The score row's measured width; the three ring diameters derive from it.
    @State private var scoreRowWidth: CGFloat = 0

    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }
    private var visibleCards: [KokkaBoardCard] {
        KokkaBoardLayout.visibleCards(orderRaw: orderRaw, hiddenRaw: hiddenRaw)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    topBar.id(Self.topAnchor)
                    header
                    ForEach(KokkaBoardLayout.rows(visibleCards)) { row in
                        rowView(row)
                    }
                }
                .padding(.horizontal, NoopMetrics.screenHPadding)
                .padding(.top, NoopMetrics.space2)
                .padding(.bottom, NoopMetrics.tabBarClearance)
            }
            .scrollIndicators(.hidden)
            .refreshable { await repo.refresh() }
            .onChange(of: scrollToTopSignal) { _, _ in
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(Self.topAnchor, anchor: .top) }
            }
        }
        .background(StrandPalette.surfaceBase.ignoresSafeArea())
        .task(id: "\(repo.refreshSeq)-\(dayCycleModeRaw)") { await load() }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showEditor) {
            KokkaBoardEditorSheet(orderRaw: $orderRaw, hiddenRaw: $hiddenRaw)
        }
    }

    private static let topAnchor = "kokka-board-top"

    // MARK: - Top bar + header

    private var topBar: some View {
        HStack(spacing: NoopMetrics.space2) {
            KokkaConnectionPill { router.openDevices() }
            Spacer(minLength: NoopMetrics.space2)
            KokkaSyncButton()
            Button { showEditor = true } label: {
                Image(systemName: "pencil")
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                    .background(Circle().fill(StrandPalette.surfaceInset))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit board")
            Button { showSettings = true } label: {
                ProfileAvatarView(imageData: profile.avatarImageData, size: NoopMetrics.compactControlSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accountEmailTrimmed.isEmpty
                                ? String(localized: "Profile and settings")
                                : String(localized: "Profile and settings, signed in as \(accountEmailTrimmed)"))
        }
    }

    private var accountEmailTrimmed: String {
        accountEmail.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: NoopMetrics.space2) {
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text("Today")
                    .font(StrandFont.title1)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(AppLanguage.activeLocale)))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: NoopMetrics.space2)
            if !accountEmailTrimmed.isEmpty {
                Button { showSettings = true } label: {
                    HStack(spacing: NoopMetrics.space1) {
                        Image(systemName: "person.crop.circle")
                            .accessibilityHidden(true)
                        Text(accountEmailTrimmed)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Signed in as \(accountEmailTrimmed)")
            }
        }
        .padding(.top, NoopMetrics.space1)
        .padding(.bottom, NoopMetrics.space2)
    }

    private var settingsSheet: some View {
        NavigationStack {
            SettingsView()
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showSettings = false }.foregroundStyle(StrandPalette.accent)
                    }
                }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: KokkaBoardRow) -> some View {
        switch row {
        case .full(let card):
            fullCard(card)
        case .pair(let a, let b):
            HStack(alignment: .top, spacing: NoopMetrics.gap) {
                tile(a)
                if let b { tile(b) } else { Color.clear.frame(maxWidth: .infinity) }
            }
        }
    }

    @ViewBuilder
    private func fullCard(_ card: KokkaBoardCard) -> some View {
        switch card {
        case .scores: scoresCard
        case .liveHeartRate: liveHeartRateCard
        case .workoutPlan: workoutPlanCard
        case .healthAlerts: KokkaHealthAlertCard()
        case .trends: trendsCard
        case .training: trainingCard
        default: tile(card)
        }
    }

    // MARK: - Scores (Battery / Sleep / Effort)

    private var scoresCard: some View {
        NoopCard(padding: NoopMetrics.cardInnerPadding) {
            HStack(alignment: .top, spacing: NoopMetrics.space2) {
                scoreColumn(label: String(localized: "Battery"), value: data.charge.pct, maxValue: 100,
                            decimals: 0, color: StrandPalette.chargeColor,
                            band: KokkaBoardLayout.batteryBand(data.charge.pct),
                            caption: chargeCaption, route: .metric(HeroRingMetric.charge))
                scoreColumn(label: String(localized: "Sleep"), value: data.rest, maxValue: 100,
                            decimals: 0, color: StrandPalette.restColor,
                            band: KokkaBoardLayout.sleepBand(data.rest),
                            caption: data.rest == nil ? String(localized: "No data") : nil,
                            route: .metric(HeroRingMetric.rest))
                scoreColumn(label: String(localized: "Effort"),
                            value: data.effort.map { UnitFormatter.effortValue($0, scale: effortScale) },
                            maxValue: effortScale == .whoop ? 21 : 100,
                            decimals: effortScale == .whoop ? 1 : 0, color: StrandPalette.effortColor,
                            // Banded on the native 0–100 axis whatever the display scale.
                            band: KokkaBoardLayout.effortBand(effort: data.effort, battery: data.charge.pct),
                            caption: data.effort == nil ? String(localized: "No data") : nil,
                            route: .metric(HeroRingMetric.effort))
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { scoreRowWidth = $0 }
        }
    }

    /// Ring diameter: about three quarters of a column, so neighbouring rings never touch.
    private var ringDiameter: CGFloat {
        let width = scoreRowWidth > 1 ? scoreRowWidth : 300
        return max(0, (width - 2 * NoopMetrics.space2) / 3 * 0.78)
    }

    /// Whether any ring has a state note; when none does, the caption line is dropped entirely.
    private var anyScoreCaption: Bool {
        chargeCaption != nil || data.rest == nil || data.effort == nil
    }

    /// The Battery ring's state note: the carried night's stamp, the calibration count, or no data.
    private var chargeCaption: String? {
        switch data.charge {
        case .scored: return nil
        case .carried(_, let caption): return caption
        case .calibrating(let nights):
            return String(localized: "Calibrating \(nights) of \(Baselines.minNightsSeed)")
        case .noData: return String(localized: "No data")
        }
    }

    /// The status token for a hero ring's traffic-light band.
    private static func bandColor(_ band: KokkaScoreBand) -> Color {
        switch band {
        case .good: return StrandPalette.statusPositive
        case .moderate: return StrandPalette.statusWarning
        case .poor: return StrandPalette.statusCritical
        }
    }

    private func scoreColumn(label: String, value: Double?, maxValue: Double, decimals: Int, color: Color,
                             band: KokkaScoreBand?,
                             caption: String?, route: TabRoute) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: NoopMetrics.space2) {
                let d = ringDiameter
                Group {
                    if let value {
                        GlowRing(fraction: value / maxValue, value: value,
                                 format: { Self.format($0, decimals: decimals) },
                                 color: band.map(Self.bandColor) ?? color, diameter: d, lineWidth: d * 0.10,
                                 numberColor: band.map(Self.bandColor))
                    } else {
                        ZStack {
                            Circle().stroke(StrandPalette.textPrimary.opacity(0.10),
                                            style: StrokeStyle(lineWidth: d * 0.10, lineCap: .round))
                            Text("–")
                                .font(GlowRing.centerFont(diameter: d))
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                        .frame(width: d, height: d)
                    }
                }
                .frame(width: d, height: d)
                Text(label.uppercased())
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                if anyScoreCaption {
                    Text(caption ?? " ")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value.map { Self.format($0, decimals: decimals) } ?? String(localized: "no data"))\(band.map { ", \($0.spokenLabel)" } ?? "")")
        .accessibilityHint("Opens the trend and readings")
    }

    // MARK: - Live heart rate

    private var liveHeartRateCard: some View {
        NavigationLink(value: TabRoute.fullDayChart) {
            NoopCard(padding: NoopMetrics.cardInnerPadding, tint: StrandPalette.metricRose) {
                KokkaLiveHeartRate(lastBanked: data.lastBankedHr)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the full-day heart rate timeline")
    }

    // MARK: - Workout plan

    private var workoutPlanCard: some View {
        Button(action: onOpenFitness) {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                HStack(spacing: NoopMetrics.space3) {
                    Image(systemName: KokkaBoardCard.workoutPlan.icon)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.accent)
                        .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                        .background(Circle().fill(StrandPalette.surfaceInset))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                        Text("Today's workout")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("Plan coming soon — browse the exercise library")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: NoopMetrics.space2)
                    Image(systemName: "chevron.right")
                        .font(StrandFont.caption.weight(.semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Metric tiles

    @ViewBuilder
    private func tile(_ card: KokkaBoardCard) -> some View {
        switch card {
        case .hrv:
            metricTile(card, value: data.hrv.map { "\(Int($0.rounded()))" }, unit: "ms",
                       context: deltaText(data.hrvDelta, unit: "ms"), tint: StrandPalette.metricCyan,
                       route: .metric("hrv"))
        case .bloodOxygen:
            metricTile(card, value: data.spo2.map { "\(Int($0.rounded()))" }, unit: "%",
                       context: data.spo2IsCandidate ? String(localized: "strap estimate (unverified)")
                                                     : data.vitalsCaption,
                       tint: StrandPalette.metricCyan,
                       route: .metric(data.spo2IsCandidate ? "spo2_candidate" : "spo2"))
        case .restingHeartRate:
            metricTile(card, value: data.restingHr.map { "\(Int($0.rounded()))" }, unit: "bpm",
                       context: deltaText(data.restingHrDelta, unit: "bpm"), tint: StrandPalette.metricRose,
                       route: .metric("rhr"))
        case .steps:
            metricTile(card, value: data.steps.map(Self.grouped), unit: "",
                       context: data.stepsIsEstimate ? String(localized: "Estimated from motion") : nil,
                       tint: StrandPalette.chargeColor,
                       route: data.stepsRoute)
        case .calories:
            metricTile(card, value: data.calories.map(Self.grouped), unit: "kcal",
                       context: String(localized: "Active, estimated"), tint: StrandPalette.metricAmber,
                       route: data.caloriesRoute)
        case .timeAsleep:
            metricTile(card, value: data.asleepMin.map { Self.duration(minutes: $0) }, unit: "",
                       context: timeAsleepContext, tint: StrandPalette.restColor, route: .sleep)
        case .respiratoryRate:
            metricTile(card, value: data.resp.map { String(format: "%.1f", locale: AppLanguage.activeLocale, $0) },
                       unit: "rpm",
                       context: data.respCaption ?? deltaText(data.respDelta, unit: "rpm", decimals: 1),
                       tint: StrandPalette.accent, route: .metric("resp_rate"))
        case .skinTemp:
            metricTile(card, value: skinTempValue, unit: "", context: skinTempContext,
                       tint: StrandPalette.metricAmber, route: .metric("skin_temp"))
        case .sleepDebt:
            metricTile(card, value: sleepDebtValue, unit: "", context: sleepDebtContext,
                       tint: StrandPalette.restColor, route: .sleep)
        case .bedtimeConsistency:
            metricTile(card, value: data.consistency.map { "\(Int($0.rounded()))" }, unit: "%",
                       context: consistencyContext, tint: StrandPalette.metricCyan, route: .sleep)
        case .scores, .liveHeartRate, .workoutPlan, .healthAlerts, .trends, .training:
            // Never reached: `KokkaBoardLayout.rows` only pairs compact cards. Kept empty rather than
            // calling `fullCard`, which would make the two builders' opaque types mutually recursive.
            EmptyView()
        }
    }

    private func metricTile(_ card: KokkaBoardCard, value: String?, unit: String, context: String?,
                            tint: Color, route: TabRoute) -> some View {
        NavigationLink(value: route) {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                    HStack(spacing: NoopMetrics.space1) {
                        Image(systemName: card.icon)
                            .font(StrandFont.caption.weight(.semibold))
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(card.title.uppercased())
                            .font(StrandFont.overline)
                            .tracking(StrandFont.overlineTracking)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
                        Text(value ?? "–")
                            .font(StrandFont.number(28))
                            .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if value != nil, !unit.isEmpty {
                            Text(unit)
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                    Text(context ?? (value == nil ? String(localized: "No data yet") : " "))
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        // Two reserved lines so a carried date stamp never truncates and paired tiles
                        // keep equal heights.
                        .lineLimit(2, reservesSpace: true)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.title), \(value.map { "\($0) \(unit)" } ?? String(localized: "no data"))")
    }

    private func deltaText(_ delta: Double?, unit: String, decimals: Int = 0) -> String? {
        guard let delta else { return nil }
        let scale = pow(10, Double(decimals))
        let rounded = (delta * scale).rounded() / scale
        if rounded == 0 { return String(localized: "On your 30-day average") }
        let magnitude = Self.format(abs(rounded), decimals: decimals)
        let signed = rounded > 0 ? "+\(magnitude)" : "−\(magnitude)"
        return String(localized: "\(signed) \(unit) vs 30-day avg")
    }

    // MARK: - New-card formatting

    private var fahrenheit: Bool {
        UnitPrefs.resolveTemperature(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
                                     override: temperatureRaw) == .fahrenheit
    }

    /// The signed deviation from baseline ("+0.2 Δ°C"), or the absolute reading while no baseline exists.
    private var skinTempValue: String? {
        if let dev = data.skinDeviation {
            return SkinTempDisplay.formatReading(.init(value: dev, kind: .deviation), fahrenheit: fahrenheit)
        }
        if let abs = data.skinAbsolute {
            return SkinTempDisplay.formatReading(.init(value: abs, kind: .absolute), fahrenheit: fahrenheit)
        }
        return nil
    }

    private var skinTempContext: String? {
        let carried = data.skinCaption.map { " · \($0)" } ?? ""
        if data.skinDeviation != nil {
            if let abs = data.skinAbsolute {
                let absText = SkinTempDisplay.formatReading(.init(value: abs, kind: .absolute), fahrenheit: fahrenheit)
                return String(localized: "\(absText) vs 30-day avg") + carried
            }
            return String(localized: "vs your baseline") + carried
        }
        return data.skinAbsolute != nil ? String(localized: "Building baseline") + carried : nil
    }

    private var sleepDebtValue: String? {
        guard let balance = data.sleepDebtMin else { return nil }
        if abs(balance) < SleepDebt.onTargetBandMin { return String(localized: "On target") }
        return Self.duration(minutes: abs(balance))
    }

    private var sleepDebtContext: String? {
        guard let balance = data.sleepDebtMin, let need = data.sleepNeedMin else { return nil }
        let needText = Self.duration(minutes: need)
        if abs(balance) < SleepDebt.onTargetBandMin {
            return String(localized: "Need \(needText) a night")
        }
        return String(localized: "Behind · need \(needText) a night")
    }

    /// "−25m vs 8h 0m need" when the sleep need is known, else "+12m vs 30-day avg"; a carried night
    /// appends its date stamp.
    private var timeAsleepContext: String? {
        guard let slept = data.asleepMin else { return nil }
        var parts: [String] = []
        if let need = data.sleepNeedMin {
            let diff = Int((slept - need).rounded())
            let mag = Self.duration(minutes: Double(abs(diff)))
            parts.append(diff == 0 ? String(localized: "On your need")
                         : String(localized: "\(diff > 0 ? "+" : "−")\(mag) vs need"))
        } else if let delta = data.asleepDelta {
            let diff = Int(delta.rounded())
            let mag = Self.duration(minutes: Double(abs(diff)))
            parts.append(diff == 0 ? String(localized: "On your 30-day average")
                         : String(localized: "\(diff > 0 ? "+" : "−")\(mag) vs 30-day avg"))
        }
        if let carried = data.asleepCaption { parts.append(carried) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var consistencyContext: String? {
        guard let latest = data.consistency else { return nil }
        if let carried = data.consistencyCarried { return carried }
        guard let typical = data.consistencyTypical else { return nil }
        let diff = Int((latest - typical).rounded())
        if diff == 0 { return String(localized: "On your typical") }
        return String(localized: "\(diff > 0 ? "+" : "−")\(abs(diff)) vs typical")
    }

    private static func duration(minutes: Double) -> String {
        let m = max(0, Int(minutes.rounded()))
        if m >= 60 { return String(localized: "\(m / 60)h \(m % 60)m") }
        return String(localized: "\(m)m")
    }

    // MARK: - Trends + training

    private var trendsCard: some View {
        NavigationLink(value: TabRoute.metricExplorer) {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    cardHeader(.trends, tint: StrandPalette.accent,
                               trailing: String(localized: "Last 14 days"))
                    trendRow(label: String(localized: "Battery"), values: data.chargeTrend,
                             unit: "%", gradient: StrandPalette.chargeGradient)
                    trendRow(label: "HRV", values: data.hrvTrend, unit: "ms",
                             gradient: Gradient(colors: [StrandPalette.metricCyan, StrandPalette.metricCyan]))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens all metrics")
    }

    private func trendRow(label: String, values: [Double], unit: String, gradient: Gradient) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Text(label)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: NoopMetrics.space10 + NoopMetrics.space6, alignment: .leading)
            Group {
                if values.count >= 2 {
                    Sparkline(values: values, gradient: gradient, lineWidth: 2, showsArea: true,
                              showsHead: true, showsHover: false)
                } else {
                    Text("Not enough data yet")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: NoopMetrics.space8)
            .frame(maxWidth: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.spaceHalf) {
                Text(values.last.map { "\(Int($0.rounded()))" } ?? "–")
                    .font(StrandFont.bodyNumber)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(unit).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            .frame(minWidth: NoopMetrics.space10 + NoopMetrics.space2, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), latest \(values.last.map { "\(Int($0.rounded())) \(unit)" } ?? String(localized: "no data"))")
    }

    private var trainingCard: some View {
        NavigationLink(value: TabRoute.workouts) {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                    cardHeader(.training, tint: StrandPalette.effortColor,
                               trailing: String(localized: "Since Monday"))
                    HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space4) {
                        statPair(value: "\(data.weekWorkouts)",
                                 label: data.weekWorkouts == 1 ? String(localized: "workout")
                                                               : String(localized: "workouts"))
                        statPair(value: Self.duration(minutes: data.weekSeconds / 60),
                                 label: String(localized: "total"))
                        Spacer(minLength: 0)
                    }
                    Text(lastWorkoutLine)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens workouts")
    }

    private var lastWorkoutLine: String {
        guard let name = data.lastWorkoutName, let date = data.lastWorkoutDate else {
            return String(localized: "No workouts logged yet")
        }
        let when = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            .locale(AppLanguage.activeLocale))
        return String(localized: "Last: \(name) · \(when)")
    }

    private func statPair(value: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
            Text(value)
                .font(StrandFont.number(28))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(label)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }

    private func cardHeader(_ card: KokkaBoardCard, tint: Color, trailing: String) -> some View {
        HStack(spacing: NoopMetrics.space1) {
            Image(systemName: card.icon)
                .font(StrandFont.caption.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(card.title.uppercased())
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: NoopMetrics.space2)
            Text(trailing)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }

    private static func format(_ v: Double, decimals: Int) -> String {
        decimals > 0
            ? String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, v)
            : "\(Int(v.rounded()))"
    }

    private static func grouped(_ v: Double) -> String {
        Int(v.rounded()).formatted(.number.locale(AppLanguage.activeLocale))
    }

    // MARK: - Data

    /// Loads every board value for TODAY, following the Liquid Today's precedence for each read-out.
    private func load() async {
        let today = repo.today ?? repo.days.last(where: { $0.day == Repository.logicalDayKey(Date()) })
        let todayKey = today?.day ?? Repository.logicalDayKey(Date())
        var next = KokkaBoardData()

        // Battery = Charge (recovery), with the #543 carry and the calibration state.
        let calNights = RecoveryScorer.calibrationNights(nightlyHrv: repo.days.map(\.avgHrv),
                                                         dayKeys: repo.days.map(\.day),
                                                         hasRecovery: today?.recovery != nil)
        let priorScored = TodayView.lastScoredRecoveryDay(days: repo.days, selectedDayKey: todayKey,
                                                          isToday: true, todayScored: today?.recovery != nil,
                                                          isCalibrating: calNights != nil)
        next.charge = LiquidTodayView.ChargeDisplay.resolve(todayRecovery: today?.recovery,
                                                             priorScored: priorScored,
                                                             calibrationNights: calNights, todayKey: todayKey)

        // Vitals, with the same per-field prior-night carry the Liquid tiles use.
        let hrvDay = Repository.lastHrvDay(days: repo.days, todayKey: todayKey)
        let rhrDay = Repository.lastRestingHrDay(days: repo.days, todayKey: todayKey)
        let vitalsDay = Repository.lastVitalsDay(days: repo.days, todayKey: todayKey)
        next.hrv = today?.avgHrv ?? hrvDay?.avgHrv
        next.restingHr = (today?.restingHr ?? rhrDay?.restingHr).map(Double.init)
        let hrvHistory = repo.days.compactMap { d in d.avgHrv.map { (day: d.day, value: $0) } }
        let rhrHistory = repo.days.compactMap { d in d.restingHr.map { (day: d.day, value: Double($0)) } }
        let hrvKey = today?.avgHrv != nil ? todayKey : (hrvDay?.day ?? todayKey)
        let rhrKey = today?.restingHr != nil ? todayKey : (rhrDay?.day ?? todayKey)
        next.hrvDelta = KokkaBoardLayout.deltaVsBaseline(value: next.hrv, history: hrvHistory, todayKey: hrvKey)
        next.restingHrDelta = KokkaBoardLayout.deltaVsBaseline(value: next.restingHr, history: rhrHistory,
                                                               todayKey: rhrKey)
        let spo2Real = today?.spo2Pct ?? vitalsDay?.spo2Pct
        if today?.spo2Pct == nil, let carried = vitalsDay, carried.spo2Pct != nil {
            next.vitalsCaption = TodayView.carriedCaption(priorDayKey: carried.day, todayKey: todayKey)
        }

        // Effort window: day-cycle onset when that mode is on, else calendar midnight → now.
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: Repository.logicalDay(Date()))
        let calendarFrom = Int(dayStart.timeIntervalSince1970)
        let calendarTo = Int(Date().timeIntervalSince1970)
        let nextDayKey = Repository.localDayKey(cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart)
        let cycleMarkers = DayCycleMode.persisted(dayCycleModeRaw) == .sleepOnset
            ? await repo.exploreSeries(key: DayCycleIntelligenceIntegration.onsetKey, source: "my-whoop") : []
        let from = cycleMarkers.last(where: { $0.day == todayKey }).map { Int($0.value) } ?? calendarFrom
        let toExclusive = cycleMarkers.last(where: { $0.day == nextDayKey }).map { Int($0.value) } ?? calendarTo
        let to = max(from, toExclusive - 1)

        async let restA = repo.exploreSeries(key: "sleep_performance", source: "my-whoop")
        async let stepsA = repo.exploreSeries(key: "steps_est", source: "my-whoop")
        async let spo2CandA = repo.exploreSeries(key: "spo2_candidate", source: "my-whoop")
        async let appleA = repo.appleDailyRows()
        let todayHr = await repo.hrSamples(from: from, to: to, limit: 200_000)

        // Effort = live in-progress strain over today's HR, floored by the stored row (#1001).
        let maxHR = profile.age > 0 ? StrainScorer.tanakaHRmax(age: Double(profile.age)) : nil
        let restHR = today?.restingHr.map(Double.init) ?? StrainScorer.defaultRestingHR
        let liveStrain = StrainScorer.strain(todayHr, maxHR: maxHR, restingHR: restHR,
                                             method: PuffinExperiment.effortMethod, sex: profile.sex)
        next.effort = StrainScorer.effectiveEffort(live: liveStrain, stored: today?.strain)
        next.lastBankedHr = todayHr.last

        // Sleep = Rest composite (sleep_performance), with the freshness-gated tail fallback (#977).
        let restSeries = await restA
        let restByDay = Dictionary(restSeries.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        next.rest = TodayView.freshRestScore(todayValue: restByDay[todayKey], lastDay: restSeries.last?.day,
                                             lastValue: restSeries.last?.value, isTodaySelected: true,
                                             todayKey: todayKey)

        // Blood oxygen: the real reading, else the opt-in strap candidate (queue 11a gating).
        let spo2Cand = await spo2CandA
        if spo2Real == nil, PuffinExperiment.spo2CandidateDisplayEnabled,
           let cand = spo2Cand.last(where: { $0.day == todayKey }) {
            next.spo2 = cand.value
            next.spo2IsCandidate = true
        } else {
            next.spo2 = spo2Real
        }

        // Steps: measured strap count, else imported Apple Health, else the motion estimate (#377).
        let apple = await appleA
        let importedSteps = apple.filter { $0.day == todayKey }.compactMap { $0.steps }.max()
        let stepsSeries = await stepsA
        let stepsEst = stepsSeries.last(where: { $0.day == todayKey })?.value ?? stepsSeries.last?.value
        next.steps = today?.steps.map(Double.init) ?? importedSteps.map(Double.init) ?? stepsEst
        next.stepsIsEstimate = today?.steps == nil && importedSteps == nil && stepsEst != nil
        if let m = MetricCatalog.todayStepsMetric(hasMeasuredSteps: today?.steps != nil,
                                                  hasImportedSteps: importedSteps != nil) {
            next.stepsRoute = .metricSourced(key: m.key, source: m.source)
        }

        // Calories: imported active energy first, else the on-device HR estimate (#616).
        let importedKcal = apple.filter { $0.day == todayKey }.compactMap { $0.activeKcal }.max()
        next.calories = importedKcal ?? today?.activeKcalEst
        if let m = MetricCatalog.todayCaloriesMetric(hasImportedKcal: importedKcal != nil,
                                                     hasOnDeviceKcal: today?.activeKcalEst != nil) {
            next.caloriesRoute = .metricSourced(key: m.key, source: m.source)
        }

        await loadHistoryCards(into: &next, today: today, todayKey: todayKey)

        guard !Task.isCancelled else { return }
        data = next
    }
}

extension KokkaBoardView {
    /// Loads the history-based cards: respiratory rate, skin temperature, sleep debt, bedtime
    /// consistency, the 14-day trends and this week's training. Each reuses the existing data path.
    fileprivate func loadHistoryCards(into next: inout KokkaBoardData, today: DailyMetric?,
                                      todayKey: String) async {
        let visible = Set(KokkaBoardLayout.visibleCards(orderRaw: orderRaw, hiddenRaw: hiddenRaw))
        let days = repo.days

        // Respiratory rate: last night, with the staleness-bounded carry (#1331), vs the 30-day mean.
        let respDay = Repository.lastRespDay(days: days, todayKey: todayKey)
        next.resp = today?.respRateBpm ?? respDay?.respRateBpm
        let respKey = today?.respRateBpm != nil ? todayKey : (respDay?.day ?? todayKey)
        let respHistory = days.compactMap { d in d.respRateBpm.map { (day: d.day, value: $0) } }
        next.respDelta = KokkaBoardLayout.deltaVsBaseline(value: next.resp, history: respHistory, todayKey: respKey)
        if today?.respRateBpm == nil, let carried = respDay, next.resp != nil {
            next.respCaption = TodayView.carriedCaption(priorDayKey: carried.day, todayKey: todayKey)
        }

        // Skin temperature. The stored "deviation" column holds a real deviation for on-device nights but
        // an ABSOLUTE °C for CSV-imported ones (#1705), so each value is classified by `SkinTempDisplay`
        // before use: a true deviation is shown as-is, an absolute is compared with the 30-day mean of
        // absolute readings. Never a raw absolute presented as a deviation.
        let skinRow = [today, Repository.lastVitalsDay(days: days, todayKey: todayKey),
                       Repository.lastSkinTempReadingDay(days: days, todayKey: todayKey)]
            .compactMap { $0 }
            .first { $0.skinTempC != nil || $0.skinTempDevC != nil }
        if let row = skinRow {
            func absolute(_ d: DailyMetric) -> Double? {
                if let c = d.skinTempC { return c }
                if let v = d.skinTempDevC, SkinTempDisplay.kind(of: v) == .absolute { return v }
                return nil
            }
            next.skinAbsolute = absolute(row)
            if let dev = row.skinTempDevC, SkinTempDisplay.kind(of: dev) == .deviation {
                next.skinDeviation = dev
            } else if let abs = next.skinAbsolute {
                let history = days.compactMap { d in absolute(d).map { (day: d.day, value: $0) } }
                next.skinDeviation = KokkaBoardLayout.deltaVsBaseline(value: abs, history: history,
                                                                      todayKey: row.day)
            }
            if row.day != todayKey {
                next.skinCaption = TodayView.carriedCaption(priorDayKey: row.day, todayKey: todayKey)
            }
        }

        // 14-day trends straight off the daily rows (the same columns the Key-Metrics sparks plot).
        let cutoff = Repository.localDayKey(
            Calendar.current.date(byAdding: .day, value: -13, to: Repository.logicalDay(Date())) ?? Date())
        let window = days.filter { $0.day >= cutoff && $0.day <= todayKey }.sorted { $0.day < $1.day }
        next.chargeTrend = window.compactMap(\.recovery)
        next.hrvTrend = window.compactMap(\.avgHrv)

        // Sleep debt + bedtime consistency: the SAME `SleepModel` the Sleep tab builds, so the ledger
        // balance and the consistency score match the Sleep tab's cards. Built only when shown.
        // Time asleep: last night's total sleep, carried (with its date) from the freshest prior night.
        let asleepRow = today?.totalSleepMin != nil ? today
            : days.filter { $0.day <= todayKey && $0.totalSleepMin != nil }.max { $0.day < $1.day }
        if let row = asleepRow, let mins = row.totalSleepMin {
            next.asleepMin = mins
            let history = days.compactMap { d in d.totalSleepMin.map { (day: d.day, value: $0) } }
            next.asleepDelta = KokkaBoardLayout.deltaVsBaseline(value: mins, history: history, todayKey: row.day)
            if row.day != todayKey {
                next.asleepCaption = TodayView.carriedCaption(priorDayKey: row.day, todayKey: todayKey)
            }
        }

        if visible.contains(.sleepDebt) || visible.contains(.bedtimeConsistency) || visible.contains(.timeAsleep) {
            let sessions = await repo.allSleepSessions()
            let habitual = await repo.habitualMidsleepSec()
            // Motion only refines the NEWEST night's staging; the ledger and consistency read history,
            // so the per-epoch motion read is limited to the last few sessions.
            let motion = await repo.sessionMotions(sessions: Array(sessions.suffix(3)))
            if let model = SleepModel.build(SleepModelInputs(days: days, sleeps: repo.sleeps,
                                                             allSessions: sessions,
                                                             importedSleep: repo.importedSleep,
                                                             habitualMidsleepSec: habitual,
                                                             motionByStart: motion)) {
                if model.sleepDebtLedger.nightCount > 0 {
                    next.sleepDebtMin = model.sleepDebtLedger.balanceMin
                }
                // The SAME nightly need the Sleep debt card's ledger was computed against.
                if model.sleepDebtLedger.needMin > 0 { next.sleepNeedMin = model.sleepDebtLedger.needMin }
                next.consistency = model.consistency.latest
                next.consistencyTypical = model.consistency.typical
                next.consistencyCarried = SleepModel.carriedMetricCaption(latestDay: model.consistency.latestDay,
                                                                          latest: model.consistency.latest)
                    .flatMap { model.consistency.latestDay == todayKey ? nil : $0 }
            }
        }

        // This week's training (Monday → now) and the most recent workout, from the workouts table.
        if visible.contains(.training) {
            let rows = await repo.workoutRows()
            let totals = KokkaBoardLayout.trainingTotals(
                rows.map { (startTs: $0.startTs, endTs: $0.endTs, durationS: $0.durationS) },
                since: KokkaBoardLayout.weekStart(Date()))
            next.weekWorkouts = totals.count
            next.weekSeconds = totals.seconds
            if let last = rows.max(by: { $0.startTs < $1.startTs }) {
                next.lastWorkoutName = WorkoutSource.displaySport(last.sport)
                next.lastWorkoutDate = Date(timeIntervalSince1970: TimeInterval(last.startTs))
            }
        }
    }
}

/// The values the board renders, resolved once per load (never in `body`).
private struct KokkaBoardData {
    var charge: LiquidTodayView.ChargeDisplay = .noData
    var rest: Double?
    var effort: Double?
    var hrv: Double?
    var hrvDelta: Double?
    var restingHr: Double?
    var restingHrDelta: Double?
    var spo2: Double?
    var spo2IsCandidate = false
    var vitalsCaption: String?
    var steps: Double?
    var stepsIsEstimate = false
    var stepsRoute: TabRoute = .metric("steps_est")
    var calories: Double?
    var caloriesRoute: TabRoute = .metric("energy_kcal")
    var lastBankedHr: HRSample?
    var asleepMin: Double?
    var asleepDelta: Double?
    var asleepCaption: String?
    var resp: Double?
    var respDelta: Double?
    var respCaption: String?
    var skinDeviation: Double?
    var skinAbsolute: Double?
    var skinCaption: String?
    var sleepDebtMin: Double?
    var sleepNeedMin: Double?
    var consistency: Double?
    var consistencyTypical: Double?
    var consistencyCarried: String?
    var chargeTrend: [Double] = []
    var hrvTrend: [Double] = []
    var weekWorkouts = 0
    var weekSeconds: Double = 0
    var lastWorkoutName: String?
    var lastWorkoutDate: Date?
}

// MARK: - LiveState leaves

/// The top-bar sync button. One tap pulls the strap's history (when a strap is connected and bonded),
/// pushes the latest days to the Kokka dashboard (when that export is set up), and reloads the board.
/// Both kicks are the existing gated entry points, so a tap while disconnected or mid-sync is safe.
/// Owns the `LiveState` / push-service observation so their ticks re-render only this button.
private struct KokkaSyncButton: View {
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var ble: BLEManager
    @EnvironmentObject private var repo: Repository
    @ObservedObject private var push = SelfHostedPushService.shared
    @State private var refreshing = false

    private var busy: Bool { refreshing || push.isRunning || (live.connected && live.backfilling) }

    var body: some View {
        Button {
            StrandHaptic.selection.play()
            refreshing = true
            Task {
                ble.syncNow()
                SelfHostedPushService.shared.trigger(.manual)
                await repo.refresh()
                try? await Task.sleep(nanoseconds: 600_000_000)
                refreshing = false
            }
        } label: {
            Group {
                if busy {
                    ProgressView().controlSize(.small).tint(StrandPalette.accent)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(StrandFont.subhead.weight(.semibold))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
            .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
            .background(Circle().fill(StrandPalette.surfaceInset))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(busy ? String(localized: "Syncing") : String(localized: "Sync now"))
        .accessibilityHint("Pulls the strap's history and sends the latest days to your dashboard")
    }
}


/// The health-alert card. Observes `AppModel` in isolation (it republishes with the live stream), so
/// only this card re-renders. An active alert reuses `HealthAlertBanner` verbatim; otherwise a compact
/// "all signals normal" state, or an honest "not enough data" when the illness watch has no result.
private struct KokkaHealthAlertCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.healthAlert != nil {
            HealthAlertBanner()
        } else {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                HStack(spacing: NoopMetrics.space3) {
                    Image(systemName: model.illnessSignal == nil ? "waveform.path" : "checkmark.seal.fill")
                        .font(StrandFont.headline)
                        .foregroundStyle(model.illnessSignal == nil ? StrandPalette.textTertiary
                                                                    : StrandPalette.statusPositive)
                        .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                        .background(Circle().fill(StrandPalette.surfaceInset))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                        Text(model.illnessSignal == nil ? String(localized: "Health watch")
                                                        : String(localized: "All signals normal"))
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(model.illnessSignal == nil
                             ? String(localized: "Needs two weeks of nights, or is off in Settings.")
                             : String(localized: "Resting HR, HRV, skin temperature and breathing are in range."))
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The top-left connection pill: whether the strap is connected right now, and whether it is offloading
/// history. Owns the `LiveState` observation so a 1 Hz tick re-renders only this pill. Taps to Devices.
private struct KokkaConnectionPill: View {
    @EnvironmentObject private var live: LiveState
    let onTap: () -> Void

    private var brand: String {
        live.activeIsWhoop ? "WHOOP" : String(localized: "Strap")
    }

    private var label: String {
        if live.connected && live.backfilling { return String(localized: "\(brand) syncing") }
        return live.connected ? String(localized: "\(brand) connected") : String(localized: "\(brand) not connected")
    }

    private var dotColor: Color {
        if live.connected && live.backfilling { return StrandPalette.accent }
        return live.connected ? StrandPalette.statusPositive : StrandPalette.textTertiary
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: NoopMetrics.space2) {
                Circle().fill(dotColor)
                    .frame(width: NoopMetrics.space2, height: NoopMetrics.space2)
                    .accessibilityHidden(true)
                Text(label)
                    .font(StrandFont.subhead.weight(.medium))
                    .foregroundStyle(live.connected ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                    .lineLimit(1)
                if live.connected && live.backfilling {
                    ProgressView().controlSize(.mini).tint(StrandPalette.accent)
                }
            }
            .padding(.horizontal, NoopMetrics.space3)
            .frame(height: NoopMetrics.compactControlSize)
            .background(Capsule().fill(StrandPalette.surfaceInset))
            .overlay(Capsule().strokeBorder(StrandPalette.hairline, lineWidth: NoopMetrics.hairlineWidth))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("Opens Devices")
    }
}

/// The live heart-rate read-out. Owns the `LiveState` observation (1 Hz) so nothing else re-renders.
/// Shows the streaming bpm with a "Live" badge, else the last banked sample with its time.
private struct KokkaLiveHeartRate: View {
    @EnvironmentObject private var live: LiveState
    let lastBanked: HRSample?

    private var liveBpm: Int? {
        guard live.connected, let hr = live.heartRate, hr > 0 else { return nil }
        return hr
    }

    private var lastSeen: HRSample? {
        let recent = live.recentHrSamples.last
        switch (recent, lastBanked) {
        case let (r?, b?): return r.ts >= b.ts ? r : b
        case let (r?, nil): return r
        case let (nil, b?): return b
        default: return nil
        }
    }

    private var bpm: Int? { liveBpm ?? lastSeen?.bpm }

    private var status: String {
        if liveBpm != nil { return String(localized: "Live") }
        if let seen = lastSeen {
            let time = Date(timeIntervalSince1970: TimeInterval(seen.ts))
                .formatted(date: .omitted, time: .shortened)
            return String(localized: "Last seen \(time)")
        }
        return live.connected ? String(localized: "Waiting for the strap") : String(localized: "Strap not connected")
    }

    var body: some View {
        HStack(alignment: .center, spacing: NoopMetrics.space3) {
            Image(systemName: KokkaBoardCard.liveHeartRate.icon)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.metricRose)
                .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                .background(Circle().fill(StrandPalette.surfaceInset))
                .symbolEffect(.pulse, isActive: liveBpm != nil)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text("HEART RATE")
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                HStack(spacing: NoopMetrics.space1) {
                    if liveBpm != nil {
                        Circle().fill(StrandPalette.statusPositive)
                            .frame(width: NoopMetrics.space1 + NoopMetrics.spaceHalf,
                                   height: NoopMetrics.space1 + NoopMetrics.spaceHalf)
                            .accessibilityHidden(true)
                    }
                    Text(status)
                        .font(StrandFont.caption)
                        .foregroundStyle(liveBpm != nil ? StrandPalette.statusPositive : StrandPalette.textTertiary)
                }
            }
            Spacer(minLength: NoopMetrics.space2)
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
                Text(bpm.map(String.init) ?? "–")
                    .font(StrandFont.number(34))
                    .foregroundStyle(bpm == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                    .contentTransition(.numericText())
                if bpm != nil {
                    Text("bpm").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, \(bpm.map { "\($0) bpm" } ?? String(localized: "no data")), \(status)")
    }
}

// MARK: - Editor

/// Reorder / hide the board's cards. Reuses the shared Shown / Hidden editor the Today and Sleep
/// customisation sheets use; writes back to the two board keys only on Save.
private struct KokkaBoardEditorSheet: View {
    @Binding var orderRaw: String
    @Binding var hiddenRaw: String
    @Environment(\.dismiss) private var dismiss

    @State private var draft: EditableLayoutDraft<KokkaBoardCard>
    private let initialDraft: EditableLayoutDraft<KokkaBoardCard>

    init(orderRaw: Binding<String>, hiddenRaw: Binding<String>) {
        _orderRaw = orderRaw
        _hiddenRaw = hiddenRaw
        let order = KokkaBoardLayout.decodeOrder(orderRaw.wrappedValue)
        let hidden = KokkaBoardLayout.decodeHidden(hiddenRaw.wrappedValue)
        var visible = order.filter { !hidden.contains($0) }
        if visible.isEmpty { visible = order }
        let d = EditableLayoutDraft(visible: visible, allItems: order)
        initialDraft = d
        _draft = State(initialValue: d)
    }

    var body: some View {
        NavigationStack {
            EditableLayoutList(
                draft: $draft,
                shownTitle: String(localized: "Shown"),
                hiddenTitle: String(localized: "Hidden"),
                title: \.title,
                subtitle: { _ in nil },
                icon: \.icon,
                tint: { _ in StrandPalette.accent },
                configurationLabel: { _ in nil },
                onConfigure: { _ in },
                onReset: {
                    draft = EditableLayoutDraft(visible: KokkaBoardCard.defaultOrder,
                                                allItems: KokkaBoardCard.defaultOrder)
                }
            ) {
                EmptyView()
            }
            .navigationTitle("Edit board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        orderRaw = KokkaBoardLayout.encode(draft.visible + draft.hidden)
                        hiddenRaw = KokkaBoardLayout.encode(draft.hidden)
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(draft != initialDraft)
        .tint(StrandPalette.accent)
    }
}
#endif
