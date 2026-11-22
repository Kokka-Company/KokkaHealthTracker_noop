import XCTest
import GRDB
@testable import WhoopStore

/// Pins the Apple `dailyMetric` client of docs/PUSH_PROTOCOL.md (protocol 1.0): encoding, identities,
/// receiver-document validation, endpoint policy, and rolling-window diffing.
final class SelfHostedPushProtocolTests: XCTestCase {
    static let sourceId = "3a3486dd-5030-4e17-a00d-a781399890f9"
    static let stateId = "5fc7b9a0-8055-4e49-a308-3a290f98d81a"

    static func record(_ day: String, sleep: Double? = nil, rhr: Int64? = nil) -> PushDailyMetricRecord {
        var data: [String: PushJSONValue] = [:]
        for c in PushDailyMetricRecord.dataColumns { data[c] = .null }
        if let sleep { data["totalSleepMin"] = .double(sleep) }
        if let rhr { data["restingHr"] = .int(rhr) }
        return PushDailyMetricRecord(day: day, data: data)
    }

    static func lines(_ data: Data) -> [String] {
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.hasSuffix("\n"))
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    // MARK: SHA-256

    func testSHA256KnownVectors() {
        XCTAssertEqual(PushSHA256.hex(PushSHA256.digest(Array("".utf8))),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(PushSHA256.hex(PushSHA256.digest(Array("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(PushSHA256.hex(PushSHA256.digest(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        XCTAssertEqual(PushSHA256.hex(PushSHA256.digest([UInt8](repeating: 0x61, count: 1000))),
                       "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3")
    }

    // MARK: Canonical JSON

    func testCanonicalJSONSortsMembersAndEscapes() throws {
        let value: PushJSONValue = .object([
            "b": .int(-3), "a": .double(61.5), "c": .string("q\"\\\n\u{01}é"), "d": .null, "e": .bool(true),
            "f": .double(300),
        ])
        XCTAssertEqual(try PushCanonicalJSON.encode(value),
                       #"{"a":61.5,"b":-3,"c":"q\"\\\n\u0001é","d":null,"e":true,"f":300.0}"#)
        XCTAssertThrowsError(try PushCanonicalJSON.encode(.double(.infinity)))
        XCTAssertThrowsError(try PushCanonicalJSON.encode(.double(.nan)))
    }

    // MARK: Batch encoding

    func testSinglePartReplacementBytes() throws {
        let window = try PushDayWindow(firstDay: "2026-08-05", lastDay: "2026-08-18")
        let records = [Self.record("2026-08-06", sleep: 420.5, rhr: 52), Self.record("2026-08-05")]
        let batches = try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "strap-1",
                                                          window: window, records: records)
        XCTAssertEqual(batches.count, 1)
        let batch = batches[0]
        let lines = Self.lines(batch.body)
        XCTAssertEqual(lines.count, 3)
        let nulls = PushDailyMetricRecord.dataColumns.sorted()
        func expectedRecord(_ day: String, _ overrides: [String: String]) -> String {
            let members = nulls.map { "\"\($0)\":\(overrides[$0] ?? "null")" }.joined(separator: ",")
            return "{\"data\":{\(members)},\"key\":{\"day\":\"\(day)\"},\"type\":\"record\"}"
        }
        // Records are sorted by natural key and carry exactly the registry members.
        XCTAssertEqual(lines[1], expectedRecord("2026-08-05", [:]))
        XCTAssertEqual(lines[2], expectedRecord("2026-08-06", ["totalSleepMin": "420.5", "restingHr": "52"]))
        let expectedHeader = "{\"batchId\":\"\(batch.batchId)\",\"delivery\":\"replace_window\",\"deviceId\":\"strap-1\","
            + "\"endCursor\":null,\"protocolVersion\":\"1.0\",\"recordCount\":2,\"sourceId\":\"\(Self.sourceId)\","
            + "\"startCursor\":null,\"stream\":\"dailyMetric\",\"type\":\"batch\",\"window\":{\"endExclusive\":\"2026-08-19\","
            + "\"part\":1,\"parts\":1,\"replacementId\":\"\(batch.replacementId)\",\"selector\":\"day\",\"startInclusive\":\"2026-08-05\"}}"
        XCTAssertEqual(lines[0], expectedHeader)
        XCTAssertTrue(PushProtocol.isCanonicalUUID(batch.batchId))
        XCTAssertTrue(PushProtocol.isCanonicalUUID(batch.replacementId))
        XCTAssertNotEqual(batch.batchId, batch.replacementId)

        // Deterministic: identical inputs give identical IDs and bytes (a retry repeats the same batch).
        let again = try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "strap-1",
                                                        window: window, records: records.reversed())
        XCTAssertEqual(again, batches)
        // Any content change produces a new batch and replacement identity.
        let changed = try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "strap-1", window: window,
                                                          records: [Self.record("2026-08-06", sleep: 421, rhr: 52), Self.record("2026-08-05")])
        XCTAssertNotEqual(changed[0].batchId, batch.batchId)
        XCTAssertNotEqual(changed[0].replacementId, batch.replacementId)
    }

    func testEmptyWindowIsOneZeroRecordPart() throws {
        let window = try PushDayWindow(firstDay: "2026-08-10", lastDay: "2026-08-10")
        let batches = try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window, records: [])
        XCTAssertEqual(batches.count, 1)
        XCTAssertEqual(batches[0].recordCount, 0)
        let lines = Self.lines(batches[0].body)
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains("\"recordCount\":0"))
        XCTAssertTrue(lines[0].contains("\"startInclusive\":\"2026-08-10\""))
        XCTAssertTrue(lines[0].contains("\"endExclusive\":\"2026-08-11\""))
    }

    func testSplitsAt5000RecordsWithSharedReplacementId() throws {
        var day = "2000-01-01"
        var records: [PushDailyMetricRecord] = []
        for _ in 0..<5_001 {
            records.append(Self.record(day, rhr: 50))
            day = PushDay.adding(1, to: day)!
        }
        let window = try PushDayWindow(firstDay: "2000-01-01", lastDay: records.last!.day)
        let batches = try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window, records: records)
        XCTAssertEqual(batches.map(\.recordCount), [5_000, 1])
        XCTAssertEqual(batches.map(\.part), [1, 2])
        XCTAssertEqual(Set(batches.map(\.parts)), [2])
        XCTAssertEqual(Set(batches.map(\.replacementId)).count, 1)
        XCTAssertEqual(Set(batches.map(\.batchId)).count, 2)
        XCTAssertTrue(batches.allSatisfy { $0.body.count <= PushProtocol.maxBodyBytes })
    }

    func testRejectsInvalidRecords() throws {
        let window = try PushDayWindow(firstDay: "2026-08-05", lastDay: "2026-08-06")
        XCTAssertThrowsError(try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window,
                                                                 records: [Self.record("2026-08-05"), Self.record("2026-08-05")]))
        XCTAssertThrowsError(try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window,
                                                                 records: [Self.record("2026-08-07")]))
        XCTAssertThrowsError(try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId.uppercased(), deviceId: "d",
                                                                 window: window, records: []))
        var bad = Self.record("2026-08-05")
        bad = PushDailyMetricRecord(day: bad.day, data: bad.data.merging(["restingHr": .double(52.5)]) { $1 })
        XCTAssertThrowsError(try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window, records: [bad]))
        let missing = PushDailyMetricRecord(day: "2026-08-05", data: ["steps": .int(1)])
        XCTAssertThrowsError(try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "d", window: window, records: [missing]))
    }

    // MARK: Acknowledgements

    private func batch() throws -> PushBatch {
        let window = try PushDayWindow(firstDay: "2026-08-05", lastDay: "2026-08-05")
        return try PushProtocol.dailyMetricBatches(sourceId: Self.sourceId, deviceId: "strap-1", window: window,
                                                   records: [Self.record("2026-08-05", rhr: 50)])[0]
    }

    private func ack(_ b: PushBatch, _ overrides: [String: String?] = [:]) -> Data {
        var members: [String: String] = [
            "protocolVersion": "\"1.0\"", "batchId": "\"\(b.batchId)\"", "stream": "\"dailyMetric\"",
            "deviceId": "\"strap-1\"", "endCursor": "null", "acceptedRows": "1", "status": "\"accepted\"",
        ]
        for (k, v) in overrides { members[k] = v }
        let body = members.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ",")
        return Data("{\(body)}".utf8)
    }

    func testAckAcceptsExactMatchAndIgnoresUnknownMembers() throws {
        let b = try batch()
        XCTAssertNoThrow(try PushAck.validate(ack(b), for: b))
        XCTAssertNoThrow(try PushAck.validate(ack(b, ["receivedAt": "\"x\""]), for: b))
    }

    func testAckRejectsEveryMismatch() throws {
        let b = try batch()
        let cases: [[String: String?]] = [
            ["protocolVersion": "\"1.1\""], ["batchId": "\"\(b.replacementId)\""], ["stream": "\"journal\""],
            ["deviceId": "\"strap-2\""], ["endCursor": "{\"rowId\":1,\"keySha256\":\"\(String(repeating: "a", count: 64))\"}"],
            ["acceptedRows": "0"], ["acceptedRows": "1.5"], ["acceptedRows": "\"1\""], ["status": "\"duplicate\""],
            ["protocolVersion": nil], ["batchId": nil], ["stream": nil], ["deviceId": nil], ["endCursor": nil],
            ["acceptedRows": nil], ["status": nil], ["command": "\"wipe\""],
        ]
        for c in cases {
            XCTAssertThrowsError(try PushAck.validate(ack(b, c), for: b), "should reject \(c)")
        }
        XCTAssertThrowsError(try PushAck.validate(Data("not json".utf8), for: b))
        XCTAssertThrowsError(try PushAck.validate(Data("[]".utf8), for: b))
        let padded = ack(b, ["pad": "\"\(String(repeating: "x", count: 16 * 1024))\""])
        XCTAssertThrowsError(try PushAck.validate(padded, for: b))
        // Duplicate members are refused rather than resolved.
        let dup = Data((String(decoding: ack(b), as: UTF8.self).dropLast() + ",\"status\":\"accepted\"}").utf8)
        XCTAssertThrowsError(try PushAck.validate(dup, for: b))
    }

    // MARK: Capabilities

    func testCapabilitiesValidation() throws {
        let ok = #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":["hrSample","dailyMetric"],"extra":{"x":1}}"#
        let caps = try PushCapabilities.parse(Data(ok.utf8))
        XCTAssertTrue(caps.acceptsDailyMetric)
        XCTAssertEqual(caps.receiverStateId, Self.stateId)
        let empty = try PushCapabilities.parse(Data(#"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[]}"#.utf8))
        XCTAssertFalse(empty.acceptsDailyMetric)

        let bad = [
            #"{"protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[]}"#,
            #"{"type":"capabilities","receiverStateId":"\#(Self.stateId)","streams":[]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","streams":[]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)"}"#,
            #"{"type":"capabilities","protocolVersion":"2.0","receiverStateId":"\#(Self.stateId)","streams":[]}"#,
            #"{"type":"other","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId.uppercased())","streams":[]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"not-a-uuid","streams":[]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":["dailyMetric","dailyMetric"]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":["ppgHrSample"]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[1]}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":"dailyMetric"}"#,
            #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[],"endpoint":"x"}"#,
            "[]", "{", "",
        ]
        for doc in bad { XCTAssertThrowsError(try PushCapabilities.parse(Data(doc.utf8)), doc) }
        let huge = #"{"type":"capabilities","protocolVersion":"1.0","receiverStateId":"\#(Self.stateId)","streams":[],"pad":"\#(String(repeating: "x", count: 16 * 1024))"}"#
        XCTAssertThrowsError(try PushCapabilities.parse(Data(huge.utf8)))
    }

    // MARK: Endpoint policy

    func testEndpointPolicy() {
        func normalized(_ s: String) -> String? { try? PushEndpointPolicy.validate(s).get().normalized }
        func problem(_ s: String) -> PushEndpointPolicy.Problem? {
            if case .failure(let p) = PushEndpointPolicy.validate(s) { return p }
            return nil
        }
        XCTAssertEqual(normalized("  HTTPS://Example.COM:443/api/noop/push "), "https://example.com/api/noop/push")
        XCTAssertEqual(normalized("https://example.com"), "https://example.com/")
        XCTAssertEqual(normalized("https://example.com:8443/p?x=1"), "https://example.com:8443/p?x=1")
        XCTAssertEqual(normalized("http://127.0.0.1:3000/api/noop/push"), "http://127.0.0.1:3000/api/noop/push")
        XCTAssertEqual(normalized("http://10.1.2.3/p"), "http://10.1.2.3/p")
        XCTAssertEqual(normalized("http://172.16.0.1/p"), "http://172.16.0.1/p")
        XCTAssertEqual(normalized("http://172.31.255.255:80/p"), "http://172.31.255.255/p")
        XCTAssertEqual(normalized("http://192.168.1.20:8080/p"), "http://192.168.1.20:8080/p")
        XCTAssertEqual(normalized("http://169.254.1.1/p"), "http://169.254.1.1/p")
        XCTAssertEqual(normalized("http://[::1]:8080/p"), "http://[::1]:8080/p")
        XCTAssertEqual(normalized("http://[fe80::1]/p"), "http://[fe80::1]/p")
        XCTAssertEqual(normalized("http://[fd12:3456::1]/p"), "http://[fd12:3456::1]/p")
        XCTAssertNotNil(normalized("http://[::ffff:192.168.0.1]/p"))

        XCTAssertEqual(problem("http://example.com/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://nas.local/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://localhost/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://8.8.8.8/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://172.32.0.1/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://10.1/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://010.0.0.1/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://[2001:db8::1]/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("http://[::ffff:8.8.8.8]/p"), .httpRequiresLocalAddress)
        XCTAssertEqual(problem("ftp://example.com/p"), .unsupportedScheme)
        XCTAssertEqual(problem("example.com/p"), .unsupportedScheme)
        XCTAssertEqual(problem("https://user:pw@example.com/p"), .userInfoNotAllowed)
        XCTAssertEqual(problem("https://example.com/p#frag"), .fragmentNotAllowed)
        XCTAssertEqual(problem("https:///p"), .missingHost)
        XCTAssertEqual(problem(""), .malformedURL)
    }

    // MARK: Days and window planning

    func testRollingWindowSpansFourteenCalendarDaysAcrossDST() {
        let days = PushDay.rollingWindow(endingAt: "2026-03-15")!
        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(days.first, "2026-03-02")
        XCTAssertEqual(days.last, "2026-03-15")
        XCTAssertEqual(Set(days).count, 14)
        XCTAssertEqual(PushDay.rollingWindow(endingAt: "2026-01-05")!.first, "2025-12-23")
        XCTAssertNil(PushDay.rollingWindow(endingAt: "2026-02-30"))
        let ny = TimeZone(identifier: "America/New_York")!
        // 2026-03-08 03:30 UTC is still 2026-03-07 in New York.
        XCTAssertEqual(PushDay.local(Date(timeIntervalSince1970: 1_772_940_600), timeZone: ny), "2026-03-07")
    }

    func testFreshNamespaceSendsFullBaseline() throws {
        let plan = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-18",
                                                        records: [Self.record("2026-08-10", rhr: 50)], previousHashes: [:]))
        XCTAssertEqual(plan.window.startInclusive, "2026-08-05")
        XCTAssertEqual(plan.window.endExclusive, "2026-08-19")
        XCTAssertEqual(plan.records.count, 1)
        XCTAssertEqual(plan.currentHashes.count, 14)
        // Nothing changed → nothing to send.
        XCTAssertNil(try PushWindowPlanner.plan(today: "2026-08-18", records: [Self.record("2026-08-10", rhr: 50)],
                                                previousHashes: plan.currentHashes))
    }

    func testSendsSmallestContiguousChangedWindow() throws {
        let base = [Self.record("2026-08-08", rhr: 50), Self.record("2026-08-10", rhr: 51), Self.record("2026-08-12", rhr: 52)]
        let first = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-18", records: base, previousHashes: [:]))

        let one = try XCTUnwrap(PushWindowPlanner.plan(
            today: "2026-08-18", records: [base[0], Self.record("2026-08-10", rhr: 60), base[2]], previousHashes: first.currentHashes))
        XCTAssertEqual(one.window.startInclusive, "2026-08-10")
        XCTAssertEqual(one.window.endExclusive, "2026-08-11")
        XCTAssertEqual(one.records.map(\.day), ["2026-08-10"])

        let span = try XCTUnwrap(PushWindowPlanner.plan(
            today: "2026-08-18", records: [Self.record("2026-08-08", rhr: 59), base[1], Self.record("2026-08-12", rhr: 61)],
            previousHashes: first.currentHashes))
        XCTAssertEqual(span.window.startInclusive, "2026-08-08")
        XCTAssertEqual(span.window.endExclusive, "2026-08-13")
        XCTAssertEqual(span.records.map(\.day), ["2026-08-08", "2026-08-10", "2026-08-12"])
    }

    func testDayThatBecomesEmptyIsSentAsEmptyWindow() throws {
        let first = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-18",
                                                         records: [Self.record("2026-08-10", rhr: 50)], previousHashes: [:]))
        let plan = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-18", records: [], previousHashes: first.currentHashes))
        XCTAssertEqual(plan.window.startInclusive, "2026-08-10")
        XCTAssertEqual(plan.window.endExclusive, "2026-08-11")
        XCTAssertTrue(plan.records.isEmpty)
    }

    func testDayRolloverOnlySendsTheNewDay() throws {
        let first = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-18",
                                                         records: [Self.record("2026-08-10", rhr: 50)], previousHashes: [:]))
        let next = try XCTUnwrap(PushWindowPlanner.plan(today: "2026-08-19",
                                                        records: [Self.record("2026-08-10", rhr: 50)], previousHashes: first.currentHashes))
        XCTAssertEqual(next.window.startInclusive, "2026-08-19")
        XCTAssertEqual(next.window.endExclusive, "2026-08-20")
    }

    // MARK: GRDB projection

    func testGRDBProjectionTypesAndDevices() async throws {
        let store = try await WhoopStore.inMemory()
        let writer = store.registryWriter
        try await writer.write { db in
            try db.execute(sql: """
                INSERT INTO dailyMetric (deviceId, day, totalSleepMin, restingHr, steps, spo2Red, avgHrv, skinTempC)
                VALUES ('strap-b', '2026-08-10', 420, 52, 8000, 1234, 1e999, 33.1),
                       ('strap-a', '2026-08-11', 400.5, 51.9, NULL, NULL, 61.25, NULL),
                       ('strap-a', '2026-07-01', 1, 1, 1, 1, 1, 1)
                """)
        }
        let source = GRDBDailyMetricPushSource(store: store)
        let devices = try await source.deviceIds()
        XCTAssertEqual(devices, ["strap-a", "strap-b"])
        let b = try await source.rows(deviceId: "strap-b", firstDay: "2026-08-05", lastDay: "2026-08-18", limit: 1001)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].data["totalSleepMin"], .double(420))
        XCTAssertEqual(b[0].data["restingHr"], .int(52))
        XCTAssertEqual(b[0].data["steps"], .int(8000))
        XCTAssertEqual(b[0].data["spo2Red"], .int(1234))
        XCTAssertEqual(b[0].data["avgHrv"], .null, "non-finite doubles are exported as null")
        XCTAssertEqual(Set(b[0].data.keys), Set(PushDailyMetricRecord.dataColumns), "platform-only columns never leak")
        let a = try await source.rows(deviceId: "strap-a", firstDay: "2026-08-05", lastDay: "2026-08-18", limit: 1001)
        XCTAssertEqual(a.map(\.day), ["2026-08-11"])
        XCTAssertEqual(a[0].data["restingHr"], .int(51), "a REAL in an integer column truncates like Cursor.getLong")
        XCTAssertEqual(a[0].data["avgHrv"], .double(61.25))
        XCTAssertNoThrow(try a[0].encodedLine())
    }
}
