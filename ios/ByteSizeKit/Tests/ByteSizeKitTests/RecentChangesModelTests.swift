import XCTest
@testable import ByteSizeKit

/// Profile › Recent changes (2026-12-07): the web app's change list, with the app and server versions.
@MainActor
final class RecentChangesModelTests: XCTestCase {
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private let health = HTTPStub.Reply.json(200, #"{"ok":true,"db":true,"version":"0.24.0"}"#)
    private let list = #"{"releases":[{"version":"0.24.0","date":"2026-12-07","title":"Favorites","fixed":["F1"],"added":["A1","A2"]},{"version":"0.23.3","date":"2026-12-06","changed":["C1"]}]}"#

    func testShowsTheServersListAndBothVersions() async {
        HTTPStub.routes(["/api/health": health, "/changelog.json": .json(200, list)])
        let m = RecentChangesModel(api: api, appVersion: "0.23.3")
        XCTAssertEqual(m.versions, "iPhone app 0.23.3")
        await m.load()
        XCTAssertEqual(m.versions, "iPhone app 0.23.3 · Server 0.24.0")
        XCTAssertEqual(m.releases.map(\.version), ["0.24.0", "0.23.3"])
        XCTAssertEqual(m.releases.first?.title, "Favorites")
        XCTAssertEqual(m.releases.first?.groups.map(\.title), ["Added", "Fixed"], "in the web's order, without empty ones")
        XCTAssertEqual(m.releases.first?.groups.first?.changes, ["A1", "A2"])
        XCTAssertEqual(m.releases.map(\.count), ["3 changes", "1 change"])
        XCTAssertNil(m.message)
    }

    /// A server from before 0.24.0 answers with the web page instead of the list.
    func testAnOlderServerSaysToUpdateIt() async {
        HTTPStub.routes(["/api/health": health, "/changelog.json": .json(200, "<!doctype html><html></html>")])
        let m = RecentChangesModel(api: api, appVersion: "0.24.0")
        await m.load()
        XCTAssertTrue(m.releases.isEmpty)
        XCTAssertEqual(m.message, RecentChangesModel.olderServer)
        XCTAssertEqual(m.versions, "iPhone app 0.24.0 · Server 0.24.0")
    }

    func testAFailureShowsTheMessageAndTryingAgainClearsIt() async {
        HTTPStub.routes(["/api/health": health, "/changelog.json": .json(500, #"{"error":"Something went wrong"}"#)])
        let m = RecentChangesModel(api: api, appVersion: "0.24.0")
        await m.load()
        XCTAssertEqual(m.message, "Something went wrong")
        HTTPStub.routes(["/api/health": health, "/changelog.json": .json(200, list)])
        await m.load()
        XCTAssertNil(m.message)
        XCTAssertEqual(m.releases.count, 2)
    }
}
