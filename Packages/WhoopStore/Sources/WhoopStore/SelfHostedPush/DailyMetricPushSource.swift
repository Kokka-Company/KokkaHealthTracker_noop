import Foundation
import GRDB

/// The two database reads the push runner needs, behind a seam so the runner is testable without SQLite.
public protocol DailyMetricPushSource: Sendable {
    /// Every distinct non-empty `dailyMetric.deviceId`.
    func deviceIds() async throws -> [String]
    /// Rows for `deviceId` with `firstDay <= day <= lastDay`, ordered by day, at most `limit` rows.
    func rows(deviceId: String, firstDay: String, lastDay: String, limit: Int) async throws -> [PushDailyMetricRecord]
}

/// GRDB projection of `dailyMetric` onto the v1 registry. An explicit column list (never `SELECT *`),
/// so platform-only columns (`avgSdnn`, `skinTempC`, `sleepHrOnly`, …) are never exported. Every
/// registry column exists in the Apple schema (v4 base + v7, v11, v23 additions), so none is
/// synthesized as null.
///
/// Typing: the six count columns are emitted as JSON integers (a REAL stored there is truncated toward
/// zero, matching Android's `Cursor.getLong`); every other member is a JSON double. A non-finite double
/// (SQLite can hold ±Inf; NaN is stored as NULL) is emitted as `null` — it has no JSON form and an
/// infinite metric carries no information. Text or blob in a numeric column is a local-data error.
public struct GRDBDailyMetricPushSource: DailyMetricPushSource {
    private let reader: any DatabaseReader

    public init(reader: any DatabaseReader) { self.reader = reader }

    public init(store: WhoopStore) { self.reader = store.registryWriter }

    public func deviceIds() async throws -> [String] {
        try await reader.read { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT deviceId FROM dailyMetric WHERE deviceId <> '' ORDER BY deviceId")
        }
    }

    public func rows(deviceId: String, firstDay: String, lastDay: String, limit: Int) async throws -> [PushDailyMetricRecord] {
        let columns = ["day"] + PushDailyMetricRecord.dataColumns
        let sql = "SELECT \(columns.joined(separator: ", ")) FROM dailyMetric "
            + "WHERE deviceId = ? AND day >= ? AND day <= ? ORDER BY day ASC LIMIT ?"
        let rows = try await reader.read { db in
            try Row.fetchAll(db, sql: sql, arguments: [deviceId, firstDay, lastDay, limit])
        }
        return try rows.map(Self.record)
    }

    static func record(_ row: Row) throws -> PushDailyMetricRecord {
        guard let day = row["day"] as String? else { throw PushProtocolError("dailyMetric day is null") }
        var data: [String: PushJSONValue] = [:]
        for column in PushDailyMetricRecord.dataColumns {
            let dbValue: DatabaseValue = row[column]
            data[column] = try wireValue(dbValue, integer: PushDailyMetricRecord.integerColumns.contains(column))
        }
        return PushDailyMetricRecord(day: day, data: data)
    }

    static func wireValue(_ value: DatabaseValue, integer: Bool) throws -> PushJSONValue {
        switch value.storage {
        case .null:
            return .null
        case .int64(let i):
            return integer ? .int(i) : .double(Double(i))
        case .double(let d):
            guard d.isFinite else { return .null }
            if integer {
                guard let truncated = Int64(exactly: d.rounded(.towardZero)) else { throw PushProtocolError("integer column out of range") }
                return .int(truncated)
            }
            return .double(d)
        case .string, .blob:
            throw PushProtocolError("non-numeric value in a numeric dailyMetric column")
        }
    }
}
