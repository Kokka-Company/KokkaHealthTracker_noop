#if os(iOS)
import BackgroundTasks
import Foundation

/// Background retry for the Kokka Dashboard export.
///
/// A push normally runs right after an offload or on foreground, inside a short
/// `beginBackgroundTask` window. When that window expires mid-run, or every in-process attempt fails
/// with a retryable error (no network, timeout, 408/429/5xx), a single `BGAppRefreshTaskRequest` is
/// left pending so iOS can wake the app later and finish the export without it being opened. The
/// request is cancelled again once a run succeeds or fails in a way only the user can fix (401, bad
/// URL, invalid acknowledgement), so a misconfigured export never keeps waking the app.
///
/// Retrying is always safe: day hashes advance only after an exact acknowledgement, and an unchanged
/// replacement is re-sent with the same `batchId` and bytes, which the receiver acknowledges again.
@MainActor
enum SelfHostedPushBackgroundScheduler {
    static let taskIdentifier = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".kokkapush"

    /// Earliest re-try after a failed or interrupted push. iOS picks the actual time.
    static let retryDelay: TimeInterval = 15 * 60

    /// Register at launch, before the first scene finishes connecting. `operation` performs one push
    /// run and returns whether it left nothing to retry.
    static func register(perform operation: @escaping @MainActor () async -> Bool) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            let completion = TaskCompletionGuard(task: task)
            let worker = Task { @MainActor in
                let done = await operation()
                guard !Task.isCancelled else { return }
                completion.finish(success: done)
            }
            task.expirationHandler = {
                worker.cancel()
                // Out of time: leave the next attempt queued rather than dropping the retry.
                Task { @MainActor in schedule() }
                completion.finish(success: false)
            }
        }
    }

    /// Keep exactly one pending request; idempotent.
    static func schedule(now: Date = Date()) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = now.addingTimeInterval(retryDelay)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }

    /// `BGTask` completion is single-shot even when normal completion races expiration.
    private final class TaskCompletionGuard: @unchecked Sendable {
        private let task: BGTask
        private let lock = NSLock()
        private var finished = false

        init(task: BGTask) { self.task = task }

        func finish(success: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: success)
            task.expirationHandler = nil
        }
    }
}
#endif
