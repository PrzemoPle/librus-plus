import XCTest
@testable import MojLibrus

@MainActor
final class TabLayoutTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "TabLayoutTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testANewUserGetsMessagesInTheBarForGood() {
        let layout = TabLayout(defaults: defaults, isNewUser: true)
        XCTAssertEqual(layout.bar, [.grades, .timetable, .messages])
        XCTAssertEqual(Set(layout.inMore), [.attendance, .announcements, .events, .notes])
        XCTAssertTrue(layout.isDefault)

        // The next launch finds data on the phone.
        XCTAssertEqual(TabLayout(defaults: defaults, isNewUser: false).bar, layout.bar)
    }

    func testAPhoneThatAlreadyUsedTheAppKeepsItsBar() {
        let layout = TabLayout(defaults: defaults, isNewUser: false)
        XCTAssertEqual(layout.bar, [.grades, .timetable, .attendance])

        // Logging out empties the cache; the bar must not change because of that.
        XCTAssertEqual(TabLayout(defaults: defaults, isNewUser: true).bar, layout.bar)
    }

    func testAChosenLayoutIsNeverReplaced() {
        defaults.set(["events", "messages", "grades"], forKey: "tabLayout.v1")
        for isNewUser in [true, false] {
            XCTAssertEqual(TabLayout(defaults: defaults, isNewUser: isNewUser).bar, [.events, .messages, .grades])
        }
    }

    func testTheCacheTellsANewUserFromAnOldOne() {
        Cache.clearAll()
        XCTAssertTrue(Cache.isEmpty)

        Cache.save([1], as: "proba")
        XCTAssertFalse(Cache.isEmpty)
        Cache.clearAll()
    }

    func testPlacingAScreenMovesTheOldOneToMore() {
        let layout = TabLayout(defaults: defaults, isNewUser: true)
        layout.set(slot: 2, to: .events)
        XCTAssertEqual(layout.bar, [.grades, .timetable, .events])
        XCTAssertTrue(layout.inMore.contains(.messages))
        XCTAssertFalse(layout.inMore.contains(.events))
    }

    func testPlacingAScreenAlreadyInTheBarSwapsSlots() {
        let layout = TabLayout(defaults: defaults, isNewUser: true)
        layout.set(slot: 0, to: .messages)
        XCTAssertEqual(layout.bar, [.messages, .timetable, .grades])
        XCTAssertEqual(Set(layout.bar).count, 3, "no duplicates")
    }

    func testFixedTabsAndOutOfRangeSlotsAreIgnored() {
        let layout = TabLayout(defaults: defaults, isNewUser: true)
        layout.set(slot: 0, to: .dashboard)
        layout.set(slot: 7, to: .events)
        XCTAssertEqual(layout.bar, TabLayout.defaultBar)
    }

    func testLayoutSurvivesANewInstanceAndResetRestoresDefault() {
        TabLayout(defaults: defaults, isNewUser: true).set(slot: 1, to: .attendance)
        let reloaded = TabLayout(defaults: defaults)
        XCTAssertEqual(reloaded.bar, [.grades, .attendance, .messages])
        reloaded.reset()
        XCTAssertEqual(TabLayout(defaults: defaults).bar, TabLayout.defaultBar)
    }

    func testCorruptStoredLayoutFallsBackToDefault() {
        defaults.set(["grades", "grades", "bogus"], forKey: "tabLayout.v1")
        XCTAssertEqual(TabLayout(defaults: defaults, isNewUser: true).bar, TabLayout.defaultBar)
        XCTAssertNil(TabLayout.validated([.grades, .grades, .events]))
        XCTAssertNil(TabLayout.validated([.grades, .events]))
        XCTAssertNil(TabLayout.validated([.grades, .events, .more]))
    }

    func testContainsCoversFixedTabs() {
        let layout = TabLayout(defaults: defaults)
        XCTAssertTrue(layout.contains(.dashboard))
        XCTAssertTrue(layout.contains(.more))
        XCTAssertTrue(layout.contains(.grades))
        XCTAssertFalse(layout.contains(.events))
    }
}
