import Foundation
import Security

/// Where the login token is kept. The app uses the Keychain; tests use memory.
public protocol TokenStore: Sendable {
    func read() -> String?
    /// nil removes it.
    func write(_ token: String?)
}

extension TokenStore {
    /// Moves a login from the old store into this one, safely: the old token is deleted only after this store
    /// holds it (read back equal). If this store already has a token it wins and the old one is just removed.
    /// Returns true when this store now holds a token and can be used; false leaves the old token untouched
    /// (the app keeps using the old store).
    @discardableResult
    public func migrate(from old: TokenStore) -> Bool {
        if read() != nil {
            old.write(nil)
            return true
        }
        guard let token = old.read() else { return false }
        write(token)
        guard read() == token else { return false } // the write didn't stick: keep the old one
        old.write(nil)
        return true
    }
}

public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    public init(_ token: String? = nil) { self.token = token }

    public func read() -> String? { lock.withLock { token } }
    public func write(_ token: String?) { lock.withLock { self.token = token } }
}

/// The login token as a generic password in the Keychain (this device only, readable after first unlock
/// so background Health sync can use it).
public struct KeychainTokenStore: TokenStore {
    public let service: String
    public let account: String
    /// The Keychain access group the item lives in (shared with the widget extension); nil = the app's own group.
    public let accessGroup: String?

    public init(service: String = "com.cwland.bytesize", account: String = "login-token", accessGroup: String? = nil) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }

    private var query: [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    public func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ token: String?) {
        SecItemDelete(query as CFDictionary)
        guard let token else { return }
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
