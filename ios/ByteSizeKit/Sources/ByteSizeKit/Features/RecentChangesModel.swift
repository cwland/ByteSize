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
    /// What's in it, in the web's order, without the empty ones.
    public var groups: [Group] {
        [("Added", added), ("Changed", changed), ("Fixed", fixed)].compactMap { title, changes in
            guard let changes, !changes.isEmpty else { return nil }
            return Group(title: title, changes: changes)
        }
    }
    public var count: String {
        let n = groups.reduce(0) { $0 + $1.changes.count }
        return "\(n) change\(n == 1 ? "" : "s")"
    }
}

struct ReleaseList: Codable, Sendable { let releases: [Release] }

/// Profile › Recent changes: the same list as the web app's What's new, with the app and server versions.
@MainActor
@Observable
public final class RecentChangesModel {
    public static let olderServer = "Your ByteSize server doesn't have this list yet. Update it to 0.24.0 or newer."

    public private(set) var releases: [Release] = []
    public private(set) var message: String?
    private var serverVersion: String?
    private let appVersion: String
    @ObservationIgnored private let api: APIClient

    public init(api: APIClient, appVersion: String) {
        self.api = api
        self.appVersion = appVersion
    }

    /// "iPhone app 0.24.0 · Server 0.24.0"
    public var versions: String { "iPhone app \(appVersion)" + (serverVersion.map { " · Server \($0)" } ?? "") }

    public func load() async {
        let health = try? await api.send(Auth.health())
        if let health { serverVersion = health.version }
        do {
            releases = try await api.send(Endpoint<ReleaseList>("GET", "/changelog.json")).releases
            message = nil
        } catch is CancellationError {
            return // the screen went away: the next appearance tries again
        } catch APIError.notByteSize where health != nil {
            message = Self.olderServer // it answered with the web page
        } catch {
            message = FoodEditorModel.errorText(error)
        }
    }
}
