import XCTest
@testable import ByteSizeKit

/// 2026-12-01: every add says "Added to <Meal>" in a pill that shows 1.5 s; the add buttons read "Add to <Meal>".
@MainActor
final class AddedNoticeTests: XCTestCase {
    /// A sleep the test finishes by hand, so the pill's time is under the test's control.
    private final class Sleeps: @unchecked Sendable {
        var waiting: [CheckedContinuation<Void, Never>] = []
        func sleep(_: Duration) async { await withCheckedContinuation { waiting.append($0) } }
        func finish(_ i: Int) { waiting[i].resume() }
    }

    private func settle() async { for _ in 0..<5 { await Task.yield() } }

    func testOneFoodSaysAddedToTheMeal() {
        XCTAssertEqual(AddedNotice.text(meal: .breakfast, count: 1), "Added to Breakfast")
    }

    func testSeveralFoodsSayHowMany() {
        XCTAssertEqual(AddedNotice.text(meal: .lunch, count: 3), "Added 3 to Lunch")
    }

    func testTheButtonSaysAddToTheMeal() {
        XCTAssertEqual(AddedNotice.buttonTitle(meal: .dinner), "Add to Dinner")
        XCTAssertEqual(AddedNotice.buttonTitle(meal: .snacks, count: 2), "Add 2 to Snacks")
    }

    func testItShowsForOneAndAHalfSeconds() {
        XCTAssertEqual(AddedNotice.visible, .milliseconds(1500))
    }

    func testShowSetsTheTextAndItClearsWhenItsTimeIsUp() async {
        let sleeps = Sleeps()
        let notice = AddedNotice(sleep: sleeps.sleep)
        notice.show(meal: .dinner)
        XCTAssertEqual(notice.text, "Added to Dinner")
        await settle()
        sleeps.finish(0)
        await settle()
        XCTAssertNil(notice.text)
    }

    func testASecondAddReplacesTheFirstAndOnlyItsOwnTimeClearsIt() async {
        let sleeps = Sleeps()
        let notice = AddedNotice(sleep: sleeps.sleep)
        notice.show(meal: .dinner)
        await settle()
        notice.show(meal: .lunch, count: 2)
        XCTAssertEqual(notice.text, "Added 2 to Lunch")
        await settle()
        sleeps.finish(0) // the first add's time: the second is still showing
        await settle()
        XCTAssertEqual(notice.text, "Added 2 to Lunch")
        sleeps.finish(1)
        await settle()
        XCTAssertNil(notice.text)
    }
}
