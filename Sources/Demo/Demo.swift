import Foundation

/// A look around the app without an account: two made-up children, with `DemoLibrus`
/// answering in place of the network. Nothing leaves the phone and nothing outlives the
/// preview. Its files have a folder of their own, and the keychain, the widgets, the
/// notifications and the calendar are left alone.
enum Demo {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var opened: DemoSchool?

    /// nil when the app talks to the real Librus.
    static var school: DemoSchool? { lock.withLock { opened } }
    static var isOn: Bool { school != nil }

    /// Stands in for every folder the app keeps data in.
    static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("Podglad", isDirectory: true)

    /// Only while logged out. Every connection made from now on until `stop()` belongs
    /// to the preview, for good: it never reaches the network, not even afterwards.
    static func start(at now: Date = Date()) -> LibrusSession {
        stop()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let school = DemoSchool(openedAt: now)
        lock.withLock { opened = school }
        // The freshest grades wait to be looked at, as they would for a parent.
        for child in school.children {
            SeenStores(account: child.login).grades.establishBaseline(school.gradesSeenBefore(by: child))
        }
        return LibrusSession(credentials: school.credentials)
    }

    static func stop() {
        lock.withLock { opened = nil }
        try? FileManager.default.removeItem(at: folder)
    }
}

#if DEBUG
extension AppState {
    /// For the pictures taken in CI: `-demo YES -screen timetable` opens the preview
    /// on one screen. Once the screen is up, an empty file appears at `PICTURE_READY`.
    func openDemoIfAsked(bar: TabLayout) async {
        let arguments = UserDefaults.standard
        if arguments.bool(forKey: "demo") {
            await openDemo()
            if let tab = arguments.string(forKey: "screen").flatMap(MainTab.init) {
                if bar.contains(tab) { selectedTab = tab } else { openedFromPulpit = tab }
            }
        }
        guard let ready = ProcessInfo.processInfo.environment["PICTURE_READY"] else { return }
        try? await Task.sleep(for: .seconds(2)) // the way to the screen is animated
        FileManager.default.createFile(atPath: ready, contents: nil)
    }
}
#endif
