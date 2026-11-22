import Foundation

/// A bounded HTTP response. Transports must cap `body` at `PushProtocol.maxResponseBytes + 1` bytes so
/// an oversized document is detectable without unbounded buffering.
public struct PushHTTPResponse: Sendable {
    public let status: Int
    public let body: Data
    public init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }
}

/// Safe, displayable failure categories. Never carries response text, URLs, or credentials.
public enum PushFailure: Error, Equatable, Sendable {
    case dns, tls, timeout, network
    case http(Int)
    case invalidCapabilities, invalidAck
    case localData, localDatabase

    /// Transport failures, 408, 429 and 5xx may be retried automatically; everything else waits for
    /// the next trigger or a configuration change.
    public var retryable: Bool {
        switch self {
        case .dns, .tls, .timeout, .network: return true
        case .http(let s): return s == 408 || s == 429 || (500...599).contains(s)
        default: return false
        }
    }

    public var category: String {
        switch self {
        case .dns: return "DNS"
        case .tls: return "TLS"
        case .timeout: return "timeout"
        case .network: return "network"
        case .http(let s): return "HTTP \(s)"
        case .invalidCapabilities: return "invalid capabilities"
        case .invalidAck: return "invalid ack"
        case .localData, .localDatabase: return "local error"
        }
    }
}

/// HTTP adapter the runner drives. Implementations send `Authorization: Bearer`, never follow redirects,
/// and throw `PushFailure` (`dns`/`tls`/`timeout`/`network`) for transport errors.
public protocol PushTransport: Sendable {
    /// `GET` with `Accept: application/json` and `NOOP-Push-Accept-Version: 1.0`.
    func capabilities() async throws -> PushHTTPResponse
    /// `POST` of one decoded NDJSON entity as `application/x-ndjson; charset=utf-8`.
    func post(_ batch: PushBatch) async throws -> PushHTTPResponse
}

/// Local progress, scoped by a namespace derived from (sourceId, normalized endpoint, protocol
/// version, receiverStateId). Values are local metadata and never transmitted.
public protocol PushProgressStore: Sendable {
    func dayHashes(namespace: String, deviceId: String) -> [String: String]
    func saveDayHashes(_ hashes: [String: String], namespace: String, deviceId: String)
    func knownDeviceIds(namespace: String) -> Set<String>
    func rememberDeviceIds(_ ids: Set<String>, namespace: String)
}

public struct PushRunOutcome: Equatable, Sendable {
    public var acceptedBatches = 0
    public var acceptedRecords = 0
    public var devices = 0
    /// False when the receiver's capability document does not list `dailyMetric` (nothing was read).
    public var streamAdvertised = true
    public var failure: PushFailure?
    public init() {}
}

/// One push attempt: capability discovery, then one checksum-minimized `dailyMetric` replacement per
/// device scope. No database read happens before a valid capability document advertises the stream,
/// and per-day hashes advance only after every part's acknowledgement validates exactly.
public struct SelfHostedPushRunner: Sendable {
    public let sourceId: String
    public let endpoint: PushEndpointPolicy.Endpoint
    public let transport: any PushTransport
    public let source: any DailyMetricPushSource
    public let progress: any PushProgressStore

    public init(sourceId: String, endpoint: PushEndpointPolicy.Endpoint, transport: any PushTransport,
                source: any DailyMetricPushSource, progress: any PushProgressStore) {
        self.sourceId = sourceId
        self.endpoint = endpoint
        self.transport = transport
        self.source = source
        self.progress = progress
    }

    /// Capability `GET` only — the "Test connection" action. Never opens the health database.
    public static func fetchCapabilities(_ transport: any PushTransport) async -> Result<PushCapabilities, PushFailure> {
        let response: PushHTTPResponse
        do {
            response = try await transport.capabilities()
        } catch let failure as PushFailure {
            return .failure(failure)
        } catch {
            return .failure(.network)
        }
        guard (200...299).contains(response.status) else { return .failure(.http(response.status)) }
        guard let caps = try? PushCapabilities.parse(response.body) else { return .failure(.invalidCapabilities) }
        return .success(caps)
    }

    /// Namespace key: SHA-256 so the stored key does not echo the endpoint URL.
    public static func namespace(sourceId: String, endpoint: String, protocolVersion: String, receiverStateId: String) -> String {
        PushSHA256.hex(PushSHA256.digest(Array(
            "noop-push-namespace\n\(sourceId)\n\(endpoint)\n\(protocolVersion)\n\(receiverStateId)".utf8)))
    }

    /// Run one attempt. `today` is the local calendar day (`YYYY-MM-DD`) the rolling window ends at.
    public func run(today: String) async -> PushRunOutcome {
        var outcome = PushRunOutcome()
        let caps: PushCapabilities
        switch await Self.fetchCapabilities(transport) {
        case .failure(let f): outcome.failure = f; return outcome
        case .success(let c): caps = c
        }
        guard caps.acceptsDailyMetric else {
            outcome.streamAdvertised = false
            return outcome
        }
        guard let days = PushDay.rollingWindow(endingAt: today) else {
            outcome.failure = .localData
            return outcome
        }
        let ns = Self.namespace(sourceId: sourceId, endpoint: endpoint.normalized,
                                protocolVersion: caps.protocolVersion, receiverStateId: caps.receiverStateId)
        let devices: [String]
        do {
            let live = Set(try await source.deviceIds().filter { !$0.isEmpty })
            progress.rememberDeviceIds(live, namespace: ns)
            devices = live.union(progress.knownDeviceIds(namespace: ns)).sorted()
        } catch {
            outcome.failure = .localDatabase
            return outcome
        }
        outcome.devices = devices.count
        for deviceId in devices {
            switch await pushDevice(deviceId, firstDay: days.first!, today: today, namespace: ns) {
            case .success(let (batches, records)):
                outcome.acceptedBatches += batches
                outcome.acceptedRecords += records
            case .failure(let f):
                // Keep the first failure, but prefer a retryable one so the scheduler retries.
                if outcome.failure == nil || (f.retryable && !(outcome.failure!.retryable)) { outcome.failure = f }
            }
        }
        return outcome
    }

    private func pushDevice(_ deviceId: String, firstDay: String, today: String,
                            namespace: String) async -> Result<(Int, Int), PushFailure> {
        let rows: [PushDailyMetricRecord]
        do {
            rows = try await source.rows(deviceId: deviceId, firstDay: firstDay, lastDay: today,
                                         limit: PushProtocol.maxSnapshotRecords + 1)
        } catch is PushProtocolError {
            return .failure(.localData)
        } catch {
            return .failure(.localDatabase)
        }
        guard rows.count <= PushProtocol.maxSnapshotRecords else { return .failure(.localData) }
        let plan: PushWindowPlan?
        let batches: [PushBatch]
        do {
            let encodedBytes = try rows.reduce(0) { $0 + (try $1.encodedLine().count) }
            guard encodedBytes <= PushProtocol.maxSnapshotEncodedBytes else { return .failure(.localData) }
            plan = try PushWindowPlanner.plan(today: today, records: rows,
                                              previousHashes: progress.dayHashes(namespace: namespace, deviceId: deviceId))
            guard let plan else { return .success((0, 0)) }
            batches = try PushProtocol.dailyMetricBatches(sourceId: sourceId, deviceId: deviceId,
                                                          window: plan.window, records: plan.records)
        } catch {
            return .failure(.localData)
        }
        for batch in batches {
            if let failure = await deliver(batch) { return .failure(failure) }
        }
        progress.saveDayHashes(plan!.currentHashes, namespace: namespace, deviceId: deviceId)
        return .success((batches.count, plan!.records.count))
    }

    private func deliver(_ batch: PushBatch) async -> PushFailure? {
        let response: PushHTTPResponse
        do {
            response = try await transport.post(batch)
        } catch let failure as PushFailure {
            return failure
        } catch {
            return .network
        }
        guard (200...299).contains(response.status) else { return .http(response.status) }
        do {
            try PushAck.validate(response.body, for: batch)
        } catch {
            return .invalidAck
        }
        return nil
    }
}
