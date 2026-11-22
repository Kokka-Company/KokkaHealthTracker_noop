import XCTest
@testable import WhoopStore

/// End-to-end runner behaviour against a scripted receiver: capability gating, baseline, elision,
/// exact-ack progress, and retry idempotency.
final class SelfHostedPushRunnerTests: XCTestCase {
    static let stateId = "5fc7b9a0-8055-4e49-a308-3a290f98d81a"

    final class FakeTransport: PushTransport, @unchecked Sendable {
        var capsBody = #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(SelfHostedPushRunnerTests.stateId)","streams":["dailyMetric"]}"#
        var capsStatus = 200
        var postFailure: PushFailure?
        var postStatus = 200
        var corruptAck = false
        var posted: [PushBatch] = []

        func capabilities() async throws -> PushHTTPResponse {
            PushHTTPResponse(status: capsStatus, body: Data(capsBody.utf8))
        }

        func post(_ batch: PushBatch) async throws -> PushHTTPResponse {
            posted.append(batch)
            if let postFailure { throw postFailure }
            let ack = #"{"protocolVersion":"1.0","batchId":"\#(batch.batchId)","stream":"dailyMetric","deviceId":"\#(batch.deviceId)","endCursor":null,"acceptedRows":\#(corruptAck ? batch.recordCount + 1 : batch.recordCount),"status":"accepted"}"#
            return PushHTTPResponse(status: postStatus, body: Data(ack.utf8))
        }
    }

    final class FakeSource: DailyMetricPushSource, @unchecked Sendable {
        var rowsByDevice: [String: [PushDailyMetricRecord]] = [:]
        var reads = 0
        func deviceIds() async throws -> [String] { reads += 1; return rowsByDevice.keys.sorted() }
        func rows(deviceId: String, firstDay: String, lastDay: String, limit: Int) async throws -> [PushDailyMetricRecord] {
            reads += 1
            return (rowsByDevice[deviceId] ?? []).filter { $0.day >= firstDay && $0.day <= lastDay }
        }
    }

    final class MemoryProgress: PushProgressStore, @unchecked Sendable {
        var hashes: [String: [String: String]] = [:]
        var devices: [String: Set<String>] = [:]
        func dayHashes(namespace: String, deviceId: String) -> [String: String] { hashes["\(namespace)/\(deviceId)"] ?? [:] }
        func saveDayHashes(_ h: [String: String], namespace: String, deviceId: String) { hashes["\(namespace)/\(deviceId)"] = h }
        func knownDeviceIds(namespace: String) -> Set<String> { devices[namespace] ?? [] }
        func rememberDeviceIds(_ ids: Set<String>, namespace: String) { devices[namespace, default: []].formUnion(ids) }
    }

    private func runner(_ t: FakeTransport, _ s: FakeSource, _ p: MemoryProgress) throws -> SelfHostedPushRunner {
        let endpoint = try PushEndpointPolicy.validate("https://dash.example/api/noop/push").get()
        return SelfHostedPushRunner(sourceId: SelfHostedPushProtocolTests.sourceId, endpoint: endpoint,
                                    transport: t, source: s, progress: p)
    }

    func testBaselineThenElisionThenChange() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)],
                          "b": [SelfHostedPushProtocolTests.record("2026-08-11", rhr: 60)]]
        let r = try runner(t, s, p)
        let first = await r.run(today: "2026-08-18")
        XCTAssertNil(first.failure)
        XCTAssertEqual(first.devices, 2)
        XCTAssertEqual(first.acceptedBatches, 2, "one request per device")
        XCTAssertEqual(t.posted.map(\.deviceId), ["a", "b"])
        XCTAssertTrue(t.posted.allSatisfy { $0.window.startInclusive == "2026-08-05" && $0.window.endExclusive == "2026-08-19" })

        t.posted = []
        let second = await r.run(today: "2026-08-18")
        XCTAssertNil(second.failure)
        XCTAssertTrue(t.posted.isEmpty, "unchanged days are not re-sent")

        s.rowsByDevice["a"] = []
        let third = await r.run(today: "2026-08-18")
        XCTAssertNil(third.failure)
        XCTAssertEqual(t.posted.count, 1)
        XCTAssertEqual(t.posted[0].recordCount, 0, "a day that became empty is an empty authoritative window")
        XCTAssertEqual(t.posted[0].window.startInclusive, "2026-08-10")
    }

    func testFailedAckKeepsProgressAndRetriesIdenticalBatch() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        let r = try runner(t, s, p)
        t.corruptAck = true
        let failed = await r.run(today: "2026-08-18")
        XCTAssertEqual(failed.failure, .invalidAck)
        XCTAssertTrue(p.hashes.isEmpty, "hashes advance only after exact acknowledgement")

        t.corruptAck = false
        t.postStatus = 503
        let unavailable = await r.run(today: "2026-08-18")
        XCTAssertEqual(unavailable.failure, .http(503))
        XCTAssertEqual(unavailable.failure?.retryable, true)

        t.postStatus = 200
        let ok = await r.run(today: "2026-08-18")
        XCTAssertNil(ok.failure)
        XCTAssertEqual(Set(t.posted.map(\.batchId)).count, 1, "every retry reuses the same batchId and bytes")
        XCTAssertEqual(Set(t.posted.map(\.body)).count, 1)
        XCTAssertFalse(p.hashes.isEmpty)
    }

    func testUnadvertisedStreamReadsNothing() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        t.capsBody = #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":["hrSample"]}"#
        let outcome = try await runner(t, s, p).run(today: "2026-08-18")
        XCTAssertFalse(outcome.streamAdvertised)
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(s.reads, 0)
        XCTAssertTrue(t.posted.isEmpty)
    }

    func testInvalidCapabilitiesAndHTTPFailuresSendNothing() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        t.capsBody = #"{"type":"capabilities","protocolVersion":"1.0","streams":["dailyMetric"]}"#
        var outcome = try await runner(t, s, p).run(today: "2026-08-18")
        XCTAssertEqual(outcome.failure, .invalidCapabilities)
        t.capsStatus = 404
        outcome = try await runner(t, s, p).run(today: "2026-08-18")
        XCTAssertEqual(outcome.failure, .http(404))
        XCTAssertEqual(outcome.failure?.retryable, false)
        XCTAssertEqual(s.reads, 0)
        XCTAssertTrue(t.posted.isEmpty)
    }

    func testReceiverStateRotationForcesFreshBaseline() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        let r = try runner(t, s, p)
        _ = await r.run(today: "2026-08-18")
        t.posted = []
        t.capsBody = #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"11111111-2222-4333-8444-555555555555","streams":["dailyMetric"]}"#
        _ = await r.run(today: "2026-08-18")
        XCTAssertEqual(t.posted.count, 1)
        XCTAssertEqual(t.posted[0].window.startInclusive, "2026-08-05")
    }

    func testRememberedDeviceStillGetsEmptyReplacement() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        let r = try runner(t, s, p)
        _ = await r.run(today: "2026-08-18")
        t.posted = []
        s.rowsByDevice = [:]
        _ = await r.run(today: "2026-08-18")
        XCTAssertEqual(t.posted.map(\.deviceId), ["a"])
        XCTAssertEqual(t.posted.first?.recordCount, 0)
    }

    func testTransportFailureIsRetryable() async throws {
        let t = FakeTransport(), s = FakeSource(), p = MemoryProgress()
        s.rowsByDevice = ["a": [SelfHostedPushProtocolTests.record("2026-08-10", rhr: 50)]]
        t.postFailure = .timeout
        let outcome = try await runner(t, s, p).run(today: "2026-08-18")
        XCTAssertEqual(outcome.failure, .timeout)
        XCTAssertEqual(outcome.failure?.retryable, true)
        XCTAssertTrue(p.hashes.isEmpty)
    }
}
