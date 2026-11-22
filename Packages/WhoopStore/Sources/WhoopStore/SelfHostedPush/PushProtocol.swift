import Foundation

/// Wire constants and the encoder for NOOP's self-hosted push protocol 1.0 (docs/PUSH_PROTOCOL.md).
///
/// The Apple client implements only the `dailyMetric` replace-window stream. Everything here is pure:
/// no network, no database, no clock — so `swift test` pins the exact bytes. The encoding mirrors the
/// Android reference (`com.noop.push.PushProtocol`): canonical sorted-member JSON lines, a batch ID that
/// is a SHA-256-derived UUID over the identity header plus the record lines, and a replacement ID over
/// the window identity plus every record line of the replacement.
public enum PushProtocol {
    public static let version = "1.0"
    public static let maxRecords = 5_000
    /// Decoded UTF-8 NDJSON bound for one request entity, newlines included.
    public static let maxBodyBytes = 4 * 1024 * 1024
    /// Bound on capability documents and acknowledgements read from the receiver.
    public static let maxResponseBytes = 16 * 1024
    /// Client-side snapshot caps for one rolling window, as on Android.
    public static let maxSnapshotRecords = 1_000
    public static let maxSnapshotEncodedBytes = 2 * 1024 * 1024
    /// Rolling window: the local calendar day plus the preceding 13 local days.
    public static let windowDays = 14

    /// The twelve v1 registry stream names. A capability document may only name a subset of these.
    public static let registryStreams: Set<String> = [
        "hrSample", "rrInterval", "event", "battery", "spo2Sample", "skinTempSample", "respSample",
        "gravitySample", "dailyMetric", "sleepSession", "workout", "journal",
    ]

    static let forbiddenRemoteControlMembers: Set<String> = [
        "command", "commands", "endpoint", "url", "cadence", "schema", "fields",
    ]

    static let placeholderUUID = "00000000-0000-0000-0000-000000000000"

    /// Lowercase canonical 8-4-4-4-12 hex UUID.
    public static func isCanonicalUUID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard bytes.count == 36 else { return false }
        for (i, b) in bytes.enumerated() {
            if [8, 13, 18, 23].contains(i) {
                if b != UInt8(ascii: "-") { return false }
            } else if !((0x30...0x39).contains(b) || (0x61...0x66).contains(b)) {
                return false
            }
        }
        return true
    }

    /// SHA-256 over `canonicalJSON(identity) + LF + lines`, folded into an RFC 4122 version-5-shaped
    /// UUID. Identical identity + bytes always yields the same ID, so a retry repeats the same batch.
    static func stableUUID(identity: PushJSONValue, lines: [[UInt8]]) throws -> String {
        var hasher = PushSHA256()
        hasher.update(try PushCanonicalJSON.encode(identity))
        hasher.update([0x0a])
        for line in lines { hasher.update(line) }
        var b = Array(hasher.finalize().prefix(16))
        b[6] = (b[6] & 0x0f) | 0x50
        b[8] = (b[8] & 0x3f) | 0x80
        let hex = PushSHA256.hex(b)
        let chars = Array(hex)
        return String(chars[0..<8]) + "-" + String(chars[8..<12]) + "-" + String(chars[12..<16]) + "-"
            + String(chars[16..<20]) + "-" + String(chars[20..<32])
    }

    static func encodeLine(_ value: PushJSONValue) throws -> [UInt8] {
        Array((try PushCanonicalJSON.encode(value) + "\n").utf8)
    }

    static func compareBytes(_ left: [UInt8], _ right: [UInt8]) -> Bool {
        for (l, r) in zip(left, right) where l != r { return l < r }
        return left.count < right.count
    }
}

// MARK: - dailyMetric registry

/// One `dailyMetric` row in wire form. `data` must carry exactly the 18 registry members.
public struct PushDailyMetricRecord: Equatable, Sendable {
    public let day: String
    public let data: [String: PushJSONValue]

    public init(day: String, data: [String: PushJSONValue]) {
        self.day = day
        self.data = data
    }

    /// Registry order of the `data` members (docs/PUSH_PROTOCOL.md, mutable stream table).
    public static let dataColumns: [String] = [
        "totalSleepMin", "efficiency", "deepMin", "remMin", "lightMin", "disturbances",
        "restingHr", "avgHrv", "recovery", "strain", "exerciseCount", "spo2Pct",
        "skinTempDevC", "respRateBpm", "steps", "activeKcalEst", "spo2Red", "spo2Ir",
    ]

    /// Count columns emitted as JSON integers; every other member is a finite double or null.
    public static let integerColumns: Set<String> = [
        "disturbances", "restingHr", "exerciseCount", "steps", "spo2Red", "spo2Ir",
    ]

    public static let stream = "dailyMetric"

    func validate() throws {
        guard PushDay.isValid(day) else { throw PushProtocolError("dailyMetric day is not YYYY-MM-DD") }
        guard Set(data.keys) == Set(Self.dataColumns), data.count == Self.dataColumns.count else {
            throw PushProtocolError("dailyMetric data does not match registry")
        }
        for column in Self.dataColumns {
            switch data[column]! {
            case .null: continue
            case .int: guard Self.integerColumns.contains(column) else { throw PushProtocolError("\(column) must be a number") }
            case .double(let d):
                guard !Self.integerColumns.contains(column), d.isFinite else {
                    throw PushProtocolError("\(column) has an invalid number")
                }
            default: throw PushProtocolError("\(column) has an invalid JSON type")
            }
        }
    }

    func encodedLine() throws -> [UInt8] {
        try validate()
        return try PushProtocol.encodeLine(.object([
            "data": .object(data),
            "key": .object(["day": .string(day)]),
            "type": .string("record"),
        ]))
    }
}

// MARK: - Days and windows

/// `YYYY-MM-DD` calendar-day arithmetic. Days are plain proleptic Gregorian dates, computed in UTC so a
/// daylight-saving transition in the user's zone can never skip or repeat a day.
public enum PushDay {
    private static var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    public static func isValid(_ day: String) -> Bool {
        let b = Array(day.utf8)
        guard b.count == 10, b[4] == UInt8(ascii: "-"), b[7] == UInt8(ascii: "-") else { return false }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] where !(0x30...0x39).contains(b[i]) { return false }
        return date(day) != nil
    }

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let comps = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let d = utc.date(from: comps) else { return nil }
        let back = utc.dateComponents([.year, .month, .day], from: d)
        guard back.year == parts[0], back.month == parts[1], back.day == parts[2] else { return nil }
        return d
    }

    static func string(_ date: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func adding(_ days: Int, to day: String) -> String? {
        guard let d = date(day), let moved = utc.date(byAdding: .day, value: days, to: d) else { return nil }
        return string(moved)
    }

    /// The local calendar day containing `instant` in `timeZone`.
    public static func local(_ instant: Date, timeZone: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let comps = c.dateComponents([.year, .month, .day], from: instant)
        return String(format: "%04d-%02d-%02d", comps.year!, comps.month!, comps.day!)
    }

    /// The 14 days of the rolling window ending at `today`, oldest first.
    public static func rollingWindow(endingAt today: String) -> [String]? {
        guard isValid(today) else { return nil }
        return (0..<PushProtocol.windowDays).reversed().compactMap { adding(-$0, to: today) }
    }
}

/// Half-open `[startInclusive, endExclusive)` day window, built from an inclusive first/last day.
public struct PushDayWindow: Equatable, Sendable {
    public let firstDay: String
    public let lastDay: String
    public var startInclusive: String { firstDay }
    public var endExclusive: String { PushDay.adding(1, to: lastDay)! }

    public init(firstDay: String, lastDay: String) throws {
        guard PushDay.isValid(firstDay), PushDay.isValid(lastDay), firstDay <= lastDay else {
            throw PushProtocolError("invalid day window")
        }
        self.firstDay = firstDay
        self.lastDay = lastDay
    }

    var selectorBounds: [String: PushJSONValue] {
        ["endExclusive": .string(endExclusive), "selector": .string("day"), "startInclusive": .string(startInclusive)]
    }
}

// MARK: - Batches

/// One encoded request entity, retained byte-for-byte until its acknowledgement validates.
public struct PushBatch: Equatable, Sendable {
    public let batchId: String
    public let replacementId: String
    public let deviceId: String
    public let stream: String
    public let recordCount: Int
    public let part: Int
    public let parts: Int
    public let window: PushDayWindow
    /// Exact decoded NDJSON entity (header line + record lines, each LF-terminated).
    public let body: Data
}

extension PushProtocol {
    /// Every bounded part of one authoritative `dailyMetric` replacement. Records are sorted by `day`;
    /// an empty record list yields exactly one zero-record part (an authoritative deletion).
    public static func dailyMetricBatches(
        sourceId: String,
        deviceId: String,
        window: PushDayWindow,
        records: [PushDailyMetricRecord]
    ) throws -> [PushBatch] {
        guard isCanonicalUUID(sourceId) else { throw PushProtocolError("sourceId must be a canonical UUID") }
        guard !deviceId.isEmpty else { throw PushProtocolError("deviceId must not be empty") }
        let sorted = records.sorted { compareBytes(Array($0.day.utf8), Array($1.day.utf8)) }
        var seen = Set<String>()
        for r in sorted {
            guard r.day >= window.startInclusive, r.day < window.endExclusive else {
                throw PushProtocolError("record outside replacement window")
            }
            guard seen.insert(r.day).inserted else { throw PushProtocolError("replace_window contains a duplicate key") }
        }
        let lines = try sorted.map { try $0.encodedLine() }
        let stream = PushDailyMetricRecord.stream
        let replacementIdentity: PushJSONValue = .object([
            "deviceId": .string(deviceId),
            "delivery": .string("replace_window"),
            "protocolVersion": .string(version),
            "sourceId": .string(sourceId),
            "stream": .string(stream),
            "window": .object(window.selectorBounds),
        ])
        let replacementId = try stableUUID(identity: replacementIdentity, lines: lines)

        func identity(part: Int, parts: Int, count: Int) -> [String: PushJSONValue] {
            var w = window.selectorBounds
            w["part"] = .int(Int64(part))
            w["parts"] = .int(Int64(parts))
            w["replacementId"] = .string(replacementId)
            return [
                "delivery": .string("replace_window"),
                "deviceId": .string(deviceId),
                "endCursor": .null,
                "protocolVersion": .string(version),
                "recordCount": .int(Int64(count)),
                "sourceId": .string(sourceId),
                "startCursor": .null,
                "stream": .string(stream),
                "type": .string("batch"),
                "window": .object(w),
            ]
        }
        func headerLine(part: Int, parts: Int, count: Int, batchId: String) throws -> [UInt8] {
            var h = identity(part: part, parts: parts, count: count)
            h["batchId"] = .string(batchId)
            return try encodeLine(.object(h))
        }

        // Split with a conservative (widest-number) header so the final header never pushes a part over.
        let wide = Int(Int32.max)
        var chunks: [[[UInt8]]] = []
        var current: [[UInt8]] = []
        var currentBytes = 0
        for line in lines {
            let next = current.count + 1
            let conservative = try headerLine(part: wide, parts: wide, count: next, batchId: placeholderUUID).count
            if next > maxRecords || conservative + currentBytes + line.count > maxBodyBytes {
                guard !current.isEmpty else { throw PushProtocolError("record exceeds the 4 MiB batch limit") }
                chunks.append(current)
                current = []
                currentBytes = 0
            }
            let single = try headerLine(part: wide, parts: wide, count: 1, batchId: placeholderUUID).count
            guard single + line.count <= maxBodyBytes else { throw PushProtocolError("record exceeds the 4 MiB batch limit") }
            current.append(line)
            currentBytes += line.count
        }
        if !current.isEmpty || chunks.isEmpty { chunks.append(current) }

        let parts = chunks.count
        return try chunks.enumerated().map { index, partLines in
            let part = index + 1
            let batchId = try stableUUID(identity: .object(identity(part: part, parts: parts, count: partLines.count)),
                                         lines: partLines)
            var body = try headerLine(part: part, parts: parts, count: partLines.count, batchId: batchId)
            for line in partLines { body.append(contentsOf: line) }
            guard partLines.count <= maxRecords, body.count <= maxBodyBytes else {
                throw PushProtocolError("batch exceeds protocol bounds")
            }
            return PushBatch(batchId: batchId, replacementId: replacementId, deviceId: deviceId, stream: stream,
                             recordCount: partLines.count, part: part, parts: parts, window: window, body: Data(body))
        }
    }

    /// Local per-day content hash (never transmitted): SHA-256 over a domain prefix and the byte-sorted
    /// canonical record lines of that day. An empty day hashes to a fixed, non-missing value, so a day
    /// that becomes empty is "changed" and a fresh namespace (no stored hashes) sends every day.
    public static func dayHash(_ records: [PushDailyMetricRecord]) throws -> String {
        let lines = try records.map { try $0.encodedLine() }.sorted(by: compareBytes)
        var hasher = PushSHA256()
        hasher.update("noop-push-day-hash\n\(version)\n\(PushDailyMetricRecord.stream)\n")
        for line in lines { hasher.update(line) }
        return PushSHA256.hex(hasher.finalize())
    }
}

// MARK: - Window planning

/// What one device needs sent for `dailyMetric`: the minimal contiguous changed window, its records,
/// and the hashes to persist once every part is acknowledged.
public struct PushWindowPlan: Equatable, Sendable {
    public let window: PushDayWindow
    public let records: [PushDailyMetricRecord]
    public let currentHashes: [String: String]
}

public enum PushWindowPlanner {
    /// Compare the current per-day hashes of the rolling window ending at `today` against `previous`.
    /// Returns nil when nothing changed. Records outside the rolling window are a local-data error.
    public static func plan(
        today: String,
        records: [PushDailyMetricRecord],
        previousHashes: [String: String]
    ) throws -> PushWindowPlan? {
        guard let days = PushDay.rollingWindow(endingAt: today) else { throw PushProtocolError("invalid today") }
        var byDay: [String: [PushDailyMetricRecord]] = [:]
        for day in days { byDay[day] = [] }
        for record in records {
            guard byDay[record.day] != nil else { throw PushProtocolError("record outside rolling window") }
            byDay[record.day]!.append(record)
        }
        var current: [String: String] = [:]
        for day in days { current[day] = try PushProtocol.dayHash(byDay[day]!) }
        let changed = days.filter { previousHashes[$0] != current[$0] }
        guard let first = changed.first, let last = changed.last else { return nil }
        let window = try PushDayWindow(firstDay: first, lastDay: last)
        let inWindow = days.filter { $0 >= first && $0 <= last }.flatMap { byDay[$0]! }
        return PushWindowPlan(window: window, records: inWindow, currentHashes: current)
    }
}

// MARK: - Receiver documents

/// A validated capability document. Only `dailyMetric` matters to this client.
public struct PushCapabilities: Equatable, Sendable {
    public let protocolVersion: String
    public let receiverStateId: String
    public let streams: Set<String>

    public var acceptsDailyMetric: Bool { streams.contains(PushDailyMetricRecord.stream) }

    /// Strict parse: ≤16 KiB, a JSON object with every required member, `type == "capabilities"`,
    /// `protocolVersion == "1.0"`, canonical `receiverStateId`, and `streams` a duplicate-free subset of
    /// the v1 registry. Unknown optional members are ignored; remote-control members are refused.
    public static func parse(_ data: Data) throws -> PushCapabilities {
        guard data.count <= PushProtocol.maxResponseBytes else { throw PushProtocolError("capabilities exceed size limit") }
        guard let obj = try PushJSONParser.parse(data).objectValue else { throw PushProtocolError("capabilities must be an object") }
        for member in ["type", "protocolVersion", "receiverStateId", "streams"] where obj[member] == nil {
            throw PushProtocolError("capabilities missing \(member)")
        }
        guard Set(obj.keys).isDisjoint(with: PushProtocol.forbiddenRemoteControlMembers) else {
            throw PushProtocolError("capabilities contain remote-control members")
        }
        guard obj["type"] == .string("capabilities"), obj["protocolVersion"] == .string(PushProtocol.version) else {
            throw PushProtocolError("unsupported capability document")
        }
        guard let stateId = obj["receiverStateId"]?.stringValue, PushProtocol.isCanonicalUUID(stateId) else {
            throw PushProtocolError("receiverStateId must be a canonical UUID")
        }
        guard case .array(let items)? = obj["streams"] else { throw PushProtocolError("streams must be an array") }
        var streams = Set<String>()
        for item in items {
            guard let name = item.stringValue else { throw PushProtocolError("stream names must be strings") }
            guard PushProtocol.registryStreams.contains(name) else { throw PushProtocolError("unknown stream") }
            guard streams.insert(name).inserted else { throw PushProtocolError("duplicate stream") }
        }
        return PushCapabilities(protocolVersion: PushProtocol.version, receiverStateId: stateId, streams: streams)
    }
}

/// Acknowledgement validation. Acceptance requires every member in the protocol's Acceptance list to
/// match the request exactly; anything else is a failed delivery even under a 2xx status.
public enum PushAck {
    public static func validate(_ data: Data, for batch: PushBatch) throws {
        guard data.count <= PushProtocol.maxResponseBytes else { throw PushProtocolError("ack exceeds size limit") }
        guard let obj = try PushJSONParser.parse(data).objectValue else { throw PushProtocolError("ack must be an object") }
        for member in ["protocolVersion", "batchId", "stream", "deviceId", "endCursor", "acceptedRows", "status"]
        where obj[member] == nil {
            throw PushProtocolError("ack missing \(member)")
        }
        guard Set(obj.keys).isDisjoint(with: PushProtocol.forbiddenRemoteControlMembers) else {
            throw PushProtocolError("ack contains remote-control members")
        }
        guard obj["protocolVersion"] == .string(PushProtocol.version) else { throw PushProtocolError("ack protocolVersion mismatch") }
        guard obj["batchId"] == .string(batch.batchId) else { throw PushProtocolError("ack batchId mismatch") }
        guard obj["stream"] == .string(batch.stream) else { throw PushProtocolError("ack stream mismatch") }
        guard obj["deviceId"] == .string(batch.deviceId) else { throw PushProtocolError("ack deviceId mismatch") }
        guard obj["endCursor"] == .null else { throw PushProtocolError("ack endCursor must be null for replace_window") }
        guard obj["acceptedRows"] == .int(Int64(batch.recordCount)) else { throw PushProtocolError("ack acceptedRows mismatch") }
        guard obj["status"] == .string("accepted") else { throw PushProtocolError("ack status is not accepted") }
    }
}
