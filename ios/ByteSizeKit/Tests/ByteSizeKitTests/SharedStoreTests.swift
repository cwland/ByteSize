import XCTest
@testable import ByteSizeKit

/// A token store whose writes never stick (a Keychain that refuses the new item).
private final class RefusingTokenStore: TokenStore, @unchecked Sendable {
    func read() -> String? { nil }
    func write(_ token: String?) {}
}

final class SharedStoreTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "SharedStoreTests-\(UUID().uuidString)")
    }

    private static let statsJSON = #"""
    {"day":"2026-12-04","asOf":"2026-12-04T18:00:00.000Z","units":"imperial",
     "calories":{"eaten":1680,"min":1500,"max":2000,"status":"in","toGo":320,"over":0},
     "protein_g":{"value":120,"min":100,"max":140},"fiber_g":{"value":18,"min":25,"max":null},"water_ml":{"value":1200,"min":null,"max":null},
     "nextShot":{"day":"2026-12-02","inDays":-2}}
    """#

    private func stats() throws -> TodayStats {
        try JSONDecoder().decode(TodayStats.self, from: Data(Self.statsJSON.utf8))
    }

    // MARK: token migration

    func testMigrateCopiesTheTokenThenDeletesTheOld() {
        let old = InMemoryTokenStore("abc"), new = InMemoryTokenStore()
        XCTAssertTrue(new.migrate(from: old))
        XCTAssertEqual(new.read(), "abc")
        XCTAssertNil(old.read())
    }

    func testMigrateKeepsAnExistingNewTokenAndDeletesTheOld() {
        let old = InMemoryTokenStore("old"), new = InMemoryTokenStore("new")
        XCTAssertTrue(new.migrate(from: old))
        XCTAssertEqual(new.read(), "new")
        XCTAssertNil(old.read())
    }

    func testMigrateLeavesTheOldTokenWhenTheNewWriteFails() {
        let old = InMemoryTokenStore("abc")
        XCTAssertFalse(RefusingTokenStore().migrate(from: old))
        XCTAssertEqual(old.read(), "abc", "the person stays signed in")
    }

    func testMigrateWithNothingToMoveSucceedsOnlyIfTheNewStoreHasATokenAlready() {
        XCTAssertFalse(InMemoryTokenStore().migrate(from: InMemoryTokenStore()))
        XCTAssertTrue(InMemoryTokenStore("new").migrate(from: InMemoryTokenStore()))
    }

    func testPrepareTokensMigratesOnceAndRemembersIt() {
        let old = InMemoryTokenStore("abc"), new = InMemoryTokenStore()
        let used = SharedStore.prepareTokens(legacy: old, shared: new, defaults: defaults) as? InMemoryTokenStore
        XCTAssertTrue(used === new)
        XCTAssertEqual(new.read(), "abc")
        XCTAssertNil(old.read())
        XCTAssertTrue(defaults.bool(forKey: "tokenMigrated"))
    }

    func testPrepareTokensDeletesALingeringOldTokenOnLaterLaunches() {
        let old = InMemoryTokenStore("abc"), new = InMemoryTokenStore()
        _ = SharedStore.prepareTokens(legacy: old, shared: new, defaults: defaults)
        // a later launch: the old item is back (e.g. restored) and is removed, the shared token is untouched
        old.write("zzz")
        let used = SharedStore.prepareTokens(legacy: old, shared: new, defaults: defaults) as? InMemoryTokenStore
        XCTAssertTrue(used === new)
        XCTAssertNil(old.read())
        XCTAssertEqual(new.read(), "abc")
    }

    func testPrepareTokensWithFlagSetAndSharedEmptyMigratesTheOldTokenInsteadOfDeletingIt() {
        defaults.set(true, forKey: "tokenMigrated")
        let old = InMemoryTokenStore("abc"), new = InMemoryTokenStore()
        let used = SharedStore.prepareTokens(legacy: old, shared: new, defaults: defaults) as? InMemoryTokenStore
        XCTAssertTrue(used === new)
        XCTAssertEqual(new.read(), "abc", "migrated, so the person stays signed in")
        XCTAssertNil(old.read())
    }

    func testPrepareTokensWithFlagSetAndSharedUnreadableKeepsTheOldToken() {
        defaults.set(true, forKey: "tokenMigrated")
        let old = InMemoryTokenStore("abc")
        _ = SharedStore.prepareTokens(legacy: old, shared: RefusingTokenStore(), defaults: defaults)
        XCTAssertEqual(old.read(), "abc", "no shared token to rely on, so nothing is deleted")
    }

    func testPrepareTokensKeepsUsingTheOldStoreWhenMigrationFails() {
        let old = InMemoryTokenStore("abc")
        let used = SharedStore.prepareTokens(legacy: old, shared: RefusingTokenStore(), defaults: defaults) as? InMemoryTokenStore
        XCTAssertTrue(used === old)
        XCTAssertEqual(old.read(), "abc")
        XCTAssertFalse(defaults.bool(forKey: "tokenMigrated"), "tries again next launch")
    }

    // MARK: keychain group

    func testKeychainGroupIsNilUntilInfoPlistHasARealValue() {
        XCTAssertNil(SharedStore.keychainGroup(from: nil))
        XCTAssertNil(SharedStore.keychainGroup(from: ""))
        XCTAssertNil(SharedStore.keychainGroup(from: "$(AppIdentifierPrefix)com.cwland.bytesize.shared"))
        XCTAssertNil(SharedStore.keychainGroup(from: 5))
        XCTAssertEqual(SharedStore.keychainGroup(from: "ABCDE12345.com.cwland.bytesize.shared"), "ABCDE12345.com.cwland.bytesize.shared")
    }

    // MARK: snapshot

    func testSnapshotRoundTripsWithItsDate() throws {
        let when = Date(timeIntervalSince1970: 1_796_000_000)
        SharedStore.saveSnapshot(try stats(), at: when, in: defaults)
        let got = try XCTUnwrap(SharedStore.snapshot(in: defaults))
        XCTAssertEqual(got.0, try stats())
        XCTAssertEqual(got.1, when)
    }

    func testNoSnapshotIsNil() {
        XCTAssertNil(SharedStore.snapshot(in: defaults))
    }

    func testCorruptSnapshotIsNil() throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults)
        defaults.set(Data("nope".utf8), forKey: "snapshot")
        XCTAssertNil(SharedStore.snapshot(in: defaults))
    }

    func testClearRemovesTheSnapshotAndTheSignInDetails() throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults)
        for key in ["serverURL", "accountId", "timeZone"] { defaults.set("x", forKey: key) }
        SharedStore.clear(in: defaults)
        XCTAssertNil(SharedStore.snapshot(in: defaults))
        for key in ["serverURL", "accountId", "timeZone"] { XCTAssertNil(defaults.object(forKey: key)) }
    }

    func testAccountTimeZoneIsTheSavedOneElseThePhones() {
        XCTAssertEqual(SharedStore.accountTimeZone(in: defaults), .current)
        defaults.set("America/Boise", forKey: "timeZone")
        XCTAssertEqual(SharedStore.accountTimeZone(in: defaults).identifier, "America/Boise")
        defaults.set("Not/AZone", forKey: "timeZone")
        XCTAssertEqual(SharedStore.accountTimeZone(in: defaults), .current)
    }
}
