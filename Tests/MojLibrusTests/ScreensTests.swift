import SwiftUI
import XCTest
@testable import MojLibrus

/// Opens the screens of the preview in a window and waits until each one stands still.
/// A screen that keeps the processor busy with nobody touching it drains the battery.
/// With `PICTURES` set, as in CI, every screen also leaves a picture in that folder.
@MainActor
final class ScreensTests: XCTestCase {
    private let suite = "screens-tests"
    private var window: UIWindow?

    override func setUp() async throws {
        FakeLibrus.install()
        Demo.stop()
        Cache.clearAll()
        Credentials.clear()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        SharedStore.testDefaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        Demo.stop()
        FakeLibrus.uninstall()
        Cache.clearAll()
        Credentials.clear()
        SharedStore.testDefaults = nil
    }

    func testTheLoginScreenRests() async throws {
        try await openApp(isDemo: false)
        await assertRest("01-logowanie")
    }

    func testTheTabsRest() async throws {
        let app = try await openApp()
        await assertRest("02-pulpit")
        app.selectedTab = .timetable
        await assertRest("03-plan")
        app.selectedTab = .grades
        await assertRest("04-oceny")
        app.selectedTab = .messages
        await assertRest("05-wiadomosci")
    }

    func testTheScreensBehindPulpitRest() async throws {
        let app = try await openApp()
        app.openedFromPulpit = .events
        await assertRest("06-terminarz")
        app.openedFromPulpit = .attendance
        await assertRest("07-frekwencja")
        app.openedFromPulpit = .announcements
        await assertRest("08-ogloszenia")
        app.selectedTab = .more
        await assertRest("09-wiecej")
    }

    func testTheDarkScreensRest() async throws {
        let app = try await openApp(style: .dark)
        await assertRest("11-ciemny-pulpit")
        app.selectedTab = .timetable
        await assertRest("12-ciemny-plan")
    }

    func testTheScreensInLargeTextRest() async throws {
        let app = try await openApp(text: .accessibilityLarge)
        await assertRest("21-duzy-tekst-pulpit")
        app.selectedTab = .timetable
        await assertRest("22-duzy-tekst-plan")
    }

    func testTheWidgetsRest() async throws {
        try await show(WidgetGallery(page: .small))
        await assertRest("31-widzety-male")
        try await show(WidgetGallery(page: .large))
        await assertRest("32-widzety-duze")
        try await show(WidgetGallery(page: .lockScreen))
        await assertRest("33-widzety-ekran-blokady")
    }

    // MARK: - The window

    @discardableResult
    private func openApp(isDemo: Bool = true, style: UIUserInterfaceStyle = .light,
                         text: UIContentSizeCategory = .large) async throws -> AppState {
        let app = AppState(session: LibrusSession(credentials: nil))
        await app.bootstrap()
        if isDemo { await app.openDemo() }
        let layout = TabLayout(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), isNewUser: true)
        try await show(RootView().environment(app).environment(SubjectColors.shared).environment(layout),
                 style: style, text: text)
        return app
    }

    private func show(_ screen: some View, style: UIUserInterfaceStyle = .light,
                      text: UIContentSizeCategory = .large) async throws {
        let new = UIWindow(windowScene: try await scene())
        new.overrideUserInterfaceStyle = style
        new.traitOverrides.preferredContentSizeCategory = text
        new.rootViewController = UIHostingController(rootView: screen)
        new.makeKeyAndVisible()
        window?.isHidden = true
        window = new
    }

    /// The first test may start before the app has its scene.
    private func scene() async throws -> UIWindowScene {
        for _ in 0..<60 {
            if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                return scene
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        return try XCTUnwrap(nil, "aplikacja nie ma okna")
    }

    // MARK: - Rest

    /// Processor time, not the clock: a slow machine makes a screen late, not busy.
    private func assertRest(_ name: String, file: StaticString = #filePath, line: UInt = #line) async {
        var used = 0.0
        for _ in 0..<25 {
            let before = processorTime()
            try? await Task.sleep(for: .seconds(1))
            used = processorTime() - before
            if used < 0.1 { return savePicture(name) }
        }
        XCTFail("\(name): po 25 s nadal \(Int(used * 100))% procesora", file: file, line: line)
    }

    private func processorTime() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1_000_000_000
    }

    private func savePicture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"], let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? picture.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
