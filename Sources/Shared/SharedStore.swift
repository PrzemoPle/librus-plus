import Foundation

/// Data shared between the app and the widget extension via an App Group.
///
/// Whoever builds the app under another account gets another App Group, so the one
/// declared here is only tried first, then those listed in the embedded provisioning
/// profile. Does nothing when none has a container.
enum SharedStore {
    static let declaredGroup = "group.pl.plewinscy.dzienniczek"
    private static let feedKey = "widget.feed.v2"
    private static let legacyKey = "widget.timetable.v1"

    private static let resolvedGroup: String? = {
        let fm = FileManager.default
        var candidates = [declaredGroup]
        candidates.append(contentsOf: provisionedAppGroups())
        for group in candidates where fm.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
            return group
        }
        return nil
    }()

    private static let groupDefaults = resolvedGroup.flatMap { UserDefaults(suiteName: $0) }

    #if DEBUG
    /// The unsigned build under test has no App Group.
    nonisolated(unsafe) static var testDefaults: UserDefaults?
    private static var defaults: UserDefaults? { testDefaults ?? groupDefaults }
    #else
    private static var defaults: UserDefaults? { groupDefaults }
    #endif

    /// The app on screen and a background refresh may write at the same time.
    private static let lock = NSLock()

    /// App groups declared in this bundle's `embedded.mobileprovision`.
    private static func provisionedAppGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let text = String(data: raw, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return [] }
        let plistText = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = plistText.data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
        if let groups = entitlements["com.apple.security.application-groups"] as? [String] { return groups }
        return []
    }

    static func load() -> WidgetFeed {
        let decoder = JSONDecoder()
        if let data = defaults?.data(forKey: feedKey), let feed = try? decoder.decode(WidgetFeed.self, from: data) {
            return feed
        }
        // Until the updated app is opened for the first time.
        if let data = defaults?.data(forKey: legacyKey), let old = try? decoder.decode(LegacyPlan.self, from: data) {
            return WidgetFeed(days: old.days, updated: old.updated, name: old.student ?? "")
        }
        return WidgetFeed()
    }

    static func update(_ change: (inout WidgetFeed) -> Void) {
        lock.withLock {
            guard let defaults else { return }
            var feed = load()
            change(&feed)
            guard let data = try? JSONEncoder().encode(feed) else { return }
            defaults.set(data, forKey: feedKey)
            defaults.removeObject(forKey: legacyKey)
        }
    }

    static func clear() {
        lock.withLock {
            defaults?.removeObject(forKey: feedKey)
            defaults?.removeObject(forKey: legacyKey)
        }
    }

    static var isAvailable: Bool { defaults != nil }

    /// Human-readable state for the diagnostic report.
    static var status: String {
        guard isAvailable else { return "brak wspólnej pamięci (App Group)" }
        let known = load().children.filter { $0.updated != nil }.count
        return known == 0 ? "OK, jeszcze bez planu" : "OK, plany dzieci: \(known)"
    }
}

/// What builds before 1.7.0 left for the widget: the plan of the selected child only.
private struct LegacyPlan: Decodable {
    let days: [WidgetFeed.Day]
    let updated: Date
    let student: String?
}
