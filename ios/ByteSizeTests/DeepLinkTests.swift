import ByteSizeKit
import XCTest
@testable import ByteSize

/// bytesize://today|track|scan (from the widgets and Control Center) → where the app goes.
@MainActor
final class DeepLinkTests: XCTestCase {
    private func route(_ s: String) -> DeepLink? { DeepLink.route(for: URL(string: s)!) }

    func testTheThreeLinksRoute() {
        XCTAssertEqual(route("bytesize://today"), .today)
        XCTAssertEqual(route("bytesize://track"), .track)
        XCTAssertEqual(route("bytesize://scan"), .scan)
    }

    func testOtherLinksAreIgnored() {
        XCTAssertNil(route("bytesize://oauth?ticket=T-1"), "the sign-in sheet's own callback")
        XCTAssertNil(route("bytesize://nonsense"))
        XCTAssertNil(route("bytesize://"))
        XCTAssertNil(route("https://track"))
        XCTAssertNil(route("other://track"))
    }

    func testHostIsCaseInsensitiveAndAPathOrQueryDoesNotMatter() {
        XCTAssertEqual(route("ByteSize://TRACK"), .track)
        XCTAssertEqual(route("bytesize://scan/"), .scan)
    }

    func testTrackAndScanOpenTheSheetsLikeThePlusMenu() {
        let shell = ShellModel()
        shell.apply(.track)
        XCTAssertEqual(shell.activeAction, .track)
        shell.apply(.scan)
        XCTAssertEqual(shell.activeAction, .scan)
    }

    func testTodayShowsTheDashboardAndClosesWhatWasOpen() {
        let shell = ShellModel()
        shell.select(.foodLog)
        shell.open(.track)
        shell.profileOpen = true
        shell.apply(.today)
        XCTAssertEqual(shell.tab, .dashboard)
        XCTAssertNil(shell.activeAction)
        XCTAssertFalse(shell.profileOpen)
    }

    func testTrackAndScanCloseProfileFirst() {
        let shell = ShellModel()
        shell.profileOpen = true
        shell.apply(.track)
        XCTAssertFalse(shell.profileOpen)
        XCTAssertEqual(shell.activeAction, .track)
        shell.profileOpen = true
        shell.apply(.scan)
        XCTAssertFalse(shell.profileOpen)
        XCTAssertEqual(shell.activeAction, .scan)
    }

    func testCloseSheetsClosesWhateverIsUp() {
        let shell = ShellModel()
        XCTAssertFalse(shell.hasSheetUp)
        shell.open(.photo)
        XCTAssertTrue(shell.hasSheetUp)
        shell.closeSheets()
        XCTAssertFalse(shell.hasSheetUp)
        shell.profileOpen = true
        XCTAssertTrue(shell.hasSheetUp)
    }

    func testTrackFromAnotherTabLeavesTheTabAlone() {
        let shell = ShellModel()
        shell.select(.goals)
        shell.apply(.track)
        XCTAssertEqual(shell.tab, .goals)
        XCTAssertEqual(shell.activeAction, .track)
    }
}
