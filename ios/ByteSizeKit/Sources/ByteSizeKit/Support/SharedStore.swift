import Foundation

/// What the app and the widget extension share: the App Group defaults (server, account, last snapshot) and the
/// Keychain group for the login token.
public enum SharedStore {
    public static let appGroup = "group.com.cwland.bytesize"
    /// Keychain service of the shared login item. Different from the old per-app item's so the two never match
    /// each other's queries (the app can see both groups once it has the entitlement).
    public static let tokenService = "com.cwland.bytesize.shared"

    enum Key {
        static let serverURL = "serverURL"
        static let accountId = "accountId"
        static let timeZone = "timeZone"
        static let snapshot = "snapshot"
        static let snapshotAt = "snapshotAt"
        static let snapshotAccount = "snapshotAccount"
        static let tokenMigrated = "tokenMigrated"
    }

    /// The App Group's defaults; the standard ones if the group can't be opened (still cleared on sign-out,
    /// because the session is handed whichever this is).
    public nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    /// The Keychain access group from Info.plist (`BSKeychainGroup`); nil when missing or still unexpanded.
    public static var keychainGroup: String? { keychainGroup(from: Bundle.main.object(forInfoDictionaryKey: "BSKeychainGroup")) }

    static func keychainGroup(from value: Any?) -> String? {
        guard let value = value as? String, !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }

    // MARK: token

    /// The token store the app should use: the shared item (migrating the old one on first launch), or the old
    /// store if the migration didn't work (tried again next launch).
    public static func prepareTokens(legacy: TokenStore, shared: TokenStore, defaults: UserDefaults = SharedStore.defaults) -> TokenStore {
        if defaults.bool(forKey: Key.tokenMigrated) {
            if shared.read() != nil {
                // Safe only because the shared item uses a different Keychain service than the old one, so this
                // delete can't hit it. Skipped while the shared item is unreadable (before first unlock); retried later.
                legacy.write(nil)
                return shared
            }
            // Shared item empty (e.g. downgraded to an old build and signed in again there): move that login over.
            if shared.migrate(from: legacy) { return shared }
            return legacy.read() != nil ? legacy : shared
        }
        if shared.migrate(from: legacy) {
            defaults.set(true, forKey: Key.tokenMigrated)
            return shared
        }
        return legacy
    }

    /// The app's token store: shared with the widgets once the keychain group is configured, else as before.
    public static func appTokens() -> TokenStore {
        let legacy = KeychainTokenStore()
        guard let group = keychainGroup else { return legacy }
        return prepareTokens(legacy: legacy, shared: KeychainTokenStore(service: tokenService, accessGroup: group))
    }

    // MARK: snapshot

    /// Who the group holds: "server|accountId" (account ids repeat across servers); nil when no account is saved.
    public static func account(in defaults: UserDefaults = SharedStore.defaults) -> String? {
        guard let id = defaults.string(forKey: Key.accountId) else { return nil }
        return identity(server: defaults.string(forKey: Key.serverURL), id: id)
    }

    static func identity(server: String?, id: String) -> String { "\(server ?? "")|\(id)" }

    /// `account` is whose numbers these are, as `account(in:)` gives it (the one the fetch was made for); nil takes the group's current account.
    public static func saveSnapshot(_ s: TodayStats, at date: Date, account: String? = nil, in defaults: UserDefaults = SharedStore.defaults) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        defaults.set(data, forKey: Key.snapshot)
        defaults.set(date.timeIntervalSince1970, forKey: Key.snapshotAt)
        // Whose numbers these are: the account in the group right now (none when signed out)
        if let id = account ?? Self.account(in: defaults) { defaults.set(id, forKey: Key.snapshotAccount) } else { defaults.removeObject(forKey: Key.snapshotAccount) }
    }

    /// The account the saved snapshot belongs to; nil if none was recorded.
    public static func snapshotAccount(in defaults: UserDefaults = SharedStore.defaults) -> String? {
        defaults.string(forKey: Key.snapshotAccount)
    }

    /// The widget's API client from what the group holds (server, account) and the shared token; nil when any is
    /// missing or the Keychain can't be read yet (before first unlock).
    public static func widgetAPI(defaults: UserDefaults = SharedStore.defaults, tokens: TokenStore? = nil, session: URLSession = .shared) -> APIClient? {
        guard defaults.string(forKey: Key.accountId) != nil,
              let typed = defaults.string(forKey: Key.serverURL), let base = ServerAddress(typed) else { return nil }
        guard let store = tokens ?? keychainGroup.map({ KeychainTokenStore(service: tokenService, accessGroup: $0) as TokenStore }),
              let token = store.read() else { return nil }
        return APIClient(base: base, token: { token }, session: session)
    }

    /// The account's time zone (the widgets' "today", midnight and "as of" times); the phone's when none is saved.
    public static func accountTimeZone(in defaults: UserDefaults = SharedStore.defaults) -> TimeZone {
        defaults.string(forKey: Key.timeZone).flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// The last good numbers and when they were fetched; nil if none or unreadable.
    public static func snapshot(in defaults: UserDefaults = SharedStore.defaults) -> (TodayStats, Date)? {
        guard let data = defaults.data(forKey: Key.snapshot),
              let stats = try? JSONDecoder().decode(TodayStats.self, from: data),
              let at = defaults.object(forKey: Key.snapshotAt) as? Double else { return nil }
        return (stats, Date(timeIntervalSince1970: at))
    }

    public static func clearSnapshot(in defaults: UserDefaults = SharedStore.defaults) {
        defaults.removeObject(forKey: Key.snapshot)
        defaults.removeObject(forKey: Key.snapshotAt)
        defaults.removeObject(forKey: Key.snapshotAccount)
    }

    /// Sign-out: forget the server, account, time zone and the snapshot.
    public static func clear(in defaults: UserDefaults = SharedStore.defaults) {
        clearSnapshot(in: defaults)
        for key in [Key.serverURL, Key.accountId, Key.timeZone] { defaults.removeObject(forKey: key) }
    }
}
