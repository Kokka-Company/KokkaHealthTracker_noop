#if os(iOS)
import Foundation
import UIKit
import WhoopStore

/// Schedules the Experimental self-hosted `dailyMetric` export.
///
/// Triggers (offload completion, foreground, "Export now") only ever *start* work: each run is a
/// detached task that reads the store through GRDB's concurrent WAL reads and talks to the network off
/// the main actor, so BLE sync, database writes and UI never wait on it. Triggers that land while a
/// run is in flight are coalesced into one follow-up run. Retryable failures (transport, 408, 429, 5xx)
/// get a finite number of backed-off attempts. If those run out, or iOS ends the run's background
/// window first, a background refresh task is left pending (`SelfHostedPushBackgroundScheduler`) so
/// the export finishes without the app being opened; the next trigger also tries again.
@MainActor
final class SelfHostedPushService: ObservableObject {
    static let shared = SelfHostedPushService()

    enum Trigger { case offload, foreground, manual }

    @Published private(set) var isRunning = false
    @Published private(set) var lastStatus: String
    @Published private(set) var lastSuccessAt: Date?

    private var current: Task<Void, Never>?
    private var rerunRequested = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// True when the last run ended with something a later attempt could still deliver.
    private var retryPending = false
    /// Delays before attempts 2, 3 and 4 of a retryable failure.
    private let retryDelays: [UInt64] = [5, 30, 120]

    private init() {
        lastStatus = UserDefaults.standard.string(forKey: SelfHostedPushSettings.lastStatusKey) ?? ""
        lastSuccessAt = UserDefaults.standard.object(forKey: SelfHostedPushSettings.lastSuccessKey) as? Date
    }

    /// Fire-and-forget entry point. A no-op unless the export is enabled and fully configured.
    func trigger(_ reason: Trigger) {
        guard SelfHostedPushSettings.isEnabled, SelfHostedPushSettings.configuredDestination() != nil else { return }
        if current != nil {
            rerunRequested = true
            return
        }
        start()
    }

    /// Entry point for the `BGAppRefreshTask`: one attempt (no in-process back-off, the refresh window
    /// is short), or wait for a run that is already in flight. Returns true when nothing is left to retry.
    func runFromBackgroundTask() async -> Bool {
        guard SelfHostedPushSettings.isEnabled, SelfHostedPushSettings.configuredDestination() != nil else {
            SelfHostedPushBackgroundScheduler.cancel()
            return true
        }
        if current == nil { start(inProcessRetries: false) }
        await current?.value
        return !retryPending
    }

    private func start(inProcessRetries: Bool = true) {
        rerunRequested = false
        isRunning = true
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "kokka-dashboard-sync") { [weak self] in
            // iOS is about to suspend the app mid-push. Stop, keep a retry queued, release the assertion.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.current?.cancel()
                self.retryPending = true
                SelfHostedPushBackgroundScheduler.schedule()
                self.endBackgroundTask()
            }
        }
        current = Task { [weak self] in
            await self?.runWithRetries(maxRetries: inProcessRetries ? nil : 0)
            guard let self else { return }
            if self.retryPending {
                SelfHostedPushBackgroundScheduler.schedule()
            } else {
                SelfHostedPushBackgroundScheduler.cancel()
            }
            self.endBackgroundTask()
            self.current = nil
            self.isRunning = false
            if self.rerunRequested, SelfHostedPushSettings.isEnabled { self.start() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func runWithRetries(maxRetries: Int? = nil) async {
        let retries = min(maxRetries ?? retryDelays.count, retryDelays.count)
        retryPending = false
        for attempt in 0...retries {
            guard SelfHostedPushSettings.isEnabled,
                  let destination = SelfHostedPushSettings.configuredDestination() else { return }
            guard let store = await AppModel.shared?.repo.storeHandle() else {
                // The store can be briefly unavailable on a background launch; try again later.
                record(.failure(.localDatabase))
                retryPending = true
                return
            }
            let sourceId = SelfHostedPushSettings.sourceId
            let today = PushDay.local(Date(), timeZone: .current)
            let outcome = await Task.detached(priority: .utility) {
                let transport = SelfHostedPushHTTPTransport(url: destination.endpoint.url, token: destination.token)
                defer { transport.close() }
                let runner = SelfHostedPushRunner(
                    sourceId: sourceId, endpoint: destination.endpoint, transport: transport,
                    source: GRDBDailyMetricPushSource(store: store), progress: UserDefaultsPushProgressStore())
                return await runner.run(today: today)
            }.value
            if let failure = outcome.failure {
                record(.failure(failure))
                // Non-retryable failures (401, bad URL, invalid ack) wait for the user to fix the
                // configuration; only transient ones keep a background retry queued.
                retryPending = failure.retryable
                guard failure.retryable, attempt < retries else { return }
                try? await Task.sleep(nanoseconds: retryDelays[attempt] * 1_000_000_000)
                if Task.isCancelled { return }
                continue
            }
            record(outcome.streamAdvertised ? .success : .notAdvertised)
            return
        }
    }

    enum RunResult { case success, notAdvertised, failure(PushFailure) }

    private func record(_ result: RunResult) {
        let defaults = UserDefaults.standard
        switch result {
        case .success:
            lastSuccessAt = Date()
            lastStatus = "OK"
            defaults.set(lastSuccessAt, forKey: SelfHostedPushSettings.lastSuccessKey)
        case .notAdvertised:
            lastStatus = "receiver does not accept dailyMetric"
        case .failure(let failure):
            lastStatus = failure.category
        }
        defaults.set(lastStatus, forKey: SelfHostedPushSettings.lastStatusKey)
    }

    /// Capability `GET` only, with the values currently in the form. Never opens the health database.
    nonisolated static func testConnection(endpoint: PushEndpointPolicy.Endpoint, token: String) async -> String {
        let transport = SelfHostedPushHTTPTransport(url: endpoint.url, token: token)
        defer { transport.close() }
        switch await SelfHostedPushRunner.fetchCapabilities(transport) {
        case .success(let caps):
            return caps.acceptsDailyMetric ? "Connected — receiver accepts dailyMetric"
                                           : "Connected — receiver does not accept dailyMetric"
        case .failure(let failure):
            return failure.category
        }
    }
}
#endif
