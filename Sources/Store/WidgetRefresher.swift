import Foundation
import WidgetKit

enum WidgetRefresher {
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Whether any widget sits on a Home or Lock Screen. Replaced in tests.
    nonisolated(unsafe) static var isInUse: @Sendable () async -> Bool = {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                continuation.resume(returning: !((try? result.get()) ?? []).isEmpty)
            }
        }
    }
}
