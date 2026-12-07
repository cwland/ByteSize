import Foundation
import Observation

/// One version in the change list.
public struct Release: Codable, Equatable, Identifiable, Sendable {
    public struct Group: Equatable, Identifiable, Sendable {
        public let title: String
        public let changes: [String]
        public var id: String { title }
    }

    public let version: String
    /// YYYY-MM-DD
    public let date: String
    public let title: String?
    let added: [String]?
    let changed: [String]?
    let fixed: [String]?

    public var id: String { version }
    public var groups: [Group] { [] }
    public var count: String { "" }
}

/// Profile › Recent changes: the same list as the web app's What's new, with the app and server versions.
@MainActor
@Observable
public final class RecentChangesModel {
    public static let olderServer = "Your ByteSize server doesn't have this list yet. Update it to 0.24.0 or newer."

    public private(set) var releases: [Release] = []
    public private(set) var message: String?
    public var versions: String { "" }

    public init(api: APIClient, appVersion: String) {}
    public func load() async {}
}
