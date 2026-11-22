import XCTest
@testable import Strand

/// Pure-logic coverage for the Kokka Today board's order / hidden codec and row grouping.
final class KokkaBoardLayoutTests: XCTestCase {

    func testDefaultOrderCoversEveryCardOnce() {
        XCTAssertEqual(Set(KokkaBoardCard.defaultOrder), Set(KokkaBoardCard.allCases))
        XCTAssertEqual(KokkaBoardCard.defaultOrder.count, KokkaBoardCard.allCases.count)
    }

    func testEmptyOrGarbageYieldsDefaultOrder() {
        XCTAssertEqual(KokkaBoardLayout.decodeOrder(""), KokkaBoardCard.defaultOrder)
        XCTAssertEqual(KokkaBoardLayout.decodeOrder("  "), KokkaBoardCard.defaultOrder)
        XCTAssertEqual(KokkaBoardLayout.decodeOrder("nope,,also-nope"), KokkaBoardCard.defaultOrder)
    }

    func testRoundTrip() {
        let order: [KokkaBoardCard] = [.steps, .scores, .training, .timeAsleep, .calories, .hrv, .liveHeartRate, .trends,
                                       .workoutPlan, .restingHeartRate, .bloodOxygen, .healthAlerts,
                                       .respiratoryRate, .skinTemp, .sleepDebt, .bedtimeConsistency]
        XCTAssertEqual(KokkaBoardLayout.decodeOrder(KokkaBoardLayout.encode(order)), order)
    }

    func testUnknownIdsDroppedDuplicatesCollapsedMissingAppended() {
        let decoded = KokkaBoardLayout.decodeOrder("steps, legacyCard ,scores,steps")
        XCTAssertEqual(Array(decoded.prefix(2)), [.steps, .scores])
        XCTAssertEqual(decoded.count, KokkaBoardCard.allCases.count)
        XCTAssertEqual(Array(decoded.dropFirst(2)),
                       KokkaBoardCard.defaultOrder.filter { $0 != .steps && $0 != .scores })
    }

    func testHiddenDecodeDropsUnknown() {
        XCTAssertEqual(KokkaBoardLayout.decodeHidden("hrv,bogus,steps"), [.hrv, .steps])
        XCTAssertEqual(KokkaBoardLayout.decodeHidden(""), [])
    }

    func testVisibleCardsNeverEmpty() {
        let allHidden = KokkaBoardLayout.encode(KokkaBoardCard.allCases)
        XCTAssertEqual(KokkaBoardLayout.visibleCards(orderRaw: "", hiddenRaw: allHidden),
                       KokkaBoardCard.defaultOrder)
        XCTAssertEqual(KokkaBoardLayout.visibleCards(orderRaw: "", hiddenRaw: "workoutPlan").count,
                       KokkaBoardCard.allCases.count - 1)
    }

    func testRowsPairCompactTiles() {
        let rows = KokkaBoardLayout.rows([.scores, .hrv, .steps, .calories, .liveHeartRate, .bloodOxygen])
        XCTAssertEqual(rows, [.full(.scores), .pair(.hrv, .steps), .pair(.calories, nil),
                              .full(.liveHeartRate), .pair(.bloodOxygen, nil)])
    }

    func testNewCardsAppendedVisibleToSavedLayouts() {
        // A layout saved before the second batch of cards: every original id, custom order, one hidden.
        let saved = "steps,scores,calories,hrv,liveHeartRate,workoutPlan,restingHeartRate,bloodOxygen"
        let added: [KokkaBoardCard] = [.timeAsleep, .healthAlerts, .respiratoryRate, .skinTemp, .sleepDebt,
                                       .bedtimeConsistency, .trends, .training]
        let order = KokkaBoardLayout.decodeOrder(saved)
        XCTAssertEqual(Array(order.suffix(added.count)), added)
        let visible = KokkaBoardLayout.visibleCards(orderRaw: saved, hiddenRaw: "hrv")
        XCTAssertEqual(Array(visible.suffix(added.count)), added)
        XCTAssertFalse(visible.contains(.hrv))
    }

    func testDefaultOrderPlacesTimeAsleepBesideCalories() {
        let order = KokkaBoardCard.defaultOrder
        let calories = order.firstIndex(of: .calories)!
        XCTAssertEqual(order[calories + 1], .timeAsleep)
        XCTAssertEqual(order[calories + 2], .healthAlerts)
        // Calories and Time asleep share one row in the default layout.
        XCTAssertTrue(KokkaBoardLayout.rows(order).contains(.pair(.calories, .timeAsleep)))
    }

    func testTimeAsleepMigrationInsertsAfterCaloriesWhenFollowedByHealthAlerts() {
        let saved = "scores,calories,healthAlerts,steps"
        let order = KokkaBoardLayout.decodeOrder(saved)
        XCTAssertEqual(Array(order.prefix(4)), [.scores, .calories, .timeAsleep, .healthAlerts])
        XCTAssertEqual(order.filter { $0 == .timeAsleep }.count, 1)
    }

    func testTimeAsleepAppendedOtherwiseAndNeverMoved() {
        // Calories not directly followed by Health alerts: plain append.
        let order = KokkaBoardLayout.decodeOrder("calories,steps,healthAlerts")
        XCTAssertEqual(Array(order.prefix(3)), [.calories, .steps, .healthAlerts])
        XCTAssertNotEqual(order[1], .timeAsleep)
        // An explicit saved position wins over the migration.
        let kept = KokkaBoardLayout.decodeOrder("timeAsleep,calories,healthAlerts")
        XCTAssertEqual(Array(kept.prefix(3)), [.timeAsleep, .calories, .healthAlerts])
    }

    func testBatteryBandBoundaries() {
        XCTAssertNil(KokkaBoardLayout.batteryBand(nil))
        XCTAssertEqual(KokkaBoardLayout.batteryBand(33), .poor)
        XCTAssertEqual(KokkaBoardLayout.batteryBand(34), .moderate)
        XCTAssertEqual(KokkaBoardLayout.batteryBand(66), .moderate)
        XCTAssertEqual(KokkaBoardLayout.batteryBand(67), .good)
        XCTAssertEqual(KokkaBoardLayout.batteryBand(66.6), .good)   // shown as 67
        XCTAssertEqual(KokkaBoardLayout.batteryBand(0), .poor)
        XCTAssertEqual(KokkaBoardLayout.batteryBand(100), .good)
    }

    func testSleepBandBoundaries() {
        XCTAssertNil(KokkaBoardLayout.sleepBand(nil))
        XCTAssertEqual(KokkaBoardLayout.sleepBand(69), .poor)
        XCTAssertEqual(KokkaBoardLayout.sleepBand(70), .moderate)
        XCTAssertEqual(KokkaBoardLayout.sleepBand(84), .moderate)
        XCTAssertEqual(KokkaBoardLayout.sleepBand(85), .good)
    }

    func testEffortBandAgainstBattery() {
        XCTAssertNil(KokkaBoardLayout.effortBand(effort: 40, battery: nil))
        XCTAssertNil(KokkaBoardLayout.effortBand(effort: nil, battery: 60))
        XCTAssertEqual(KokkaBoardLayout.effortBand(effort: 60, battery: 60), .good)
        XCTAssertEqual(KokkaBoardLayout.effortBand(effort: 61, battery: 60), .moderate)
        XCTAssertEqual(KokkaBoardLayout.effortBand(effort: 80, battery: 60), .moderate)
        XCTAssertEqual(KokkaBoardLayout.effortBand(effort: 81, battery: 60), .poor)
        XCTAssertEqual(KokkaBoardLayout.effortBand(effort: 10, battery: 30), .good)
    }

    func testTrainingTotals() {
        let since = Date(timeIntervalSince1970: 1_000)
        let totals = KokkaBoardLayout.trainingTotals(
            [(startTs: 900, endTs: 2_000, durationS: 600),      // before the week: excluded
             (startTs: 1_000, endTs: 1_600, durationS: nil),    // span fallback: 600 s
             (startTs: 5_000, endTs: 4_000, durationS: nil),    // bad span: 0 s
             (startTs: 6_000, endTs: 9_000, durationS: 1_800)],
            since: since)
        XCTAssertEqual(totals.count, 3)
        XCTAssertEqual(totals.seconds, 2_400)
    }

    func testWeekStartIsMonday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let thursday = cal.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 15))!
        let start = KokkaBoardLayout.weekStart(thursday, calendar: cal)
        XCTAssertEqual(cal.dateComponents([.year, .month, .day, .hour], from: start),
                       DateComponents(year: 2026, month: 11, day: 16, hour: 0))
    }

    func testDeltaVsBaseline() {
        let history = (1...10).map { (day: String(format: "2026-01-%02d", $0), value: 50.0) }
        XCTAssertEqual(KokkaBoardLayout.deltaVsBaseline(value: 55, history: history, todayKey: "2026-01-11"), 5)
        // Today's own row is excluded from the baseline.
        XCTAssertEqual(KokkaBoardLayout.deltaVsBaseline(value: 55, history: history + [("2026-01-11", 90)],
                                                        todayKey: "2026-01-11"), 5)
        // Too little history, or no value, yields nil.
        XCTAssertNil(KokkaBoardLayout.deltaVsBaseline(value: 55, history: Array(history.prefix(3)),
                                                      todayKey: "2026-01-11"))
        XCTAssertNil(KokkaBoardLayout.deltaVsBaseline(value: nil, history: history, todayKey: "2026-01-11"))
    }
}
