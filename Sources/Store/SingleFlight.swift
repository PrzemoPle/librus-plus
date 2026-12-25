import Foundation

/// Runs at most one job per key; everyone who asks meanwhile waits for that one.
///
/// The job lives in its own task, so a view that disappears (and cancels its
/// `.task`) doesn't abort a download the rest of the app is waiting for.
@MainActor
final class SingleFlight {
    private var running: [String: Task<Void, Never>] = [:]

    func run(_ key: String, _ job: @escaping @MainActor () async -> Void) async {
        if let task = running[key] {
            await task.value
            return
        }
        let task = Task { @MainActor in
            await job()
            running[key] = nil
        }
        running[key] = task
        await task.value
    }

    func cancelAll() {
        running.values.forEach { $0.cancel() }
    }
}
