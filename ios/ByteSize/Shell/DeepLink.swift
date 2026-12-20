import ByteSizeKit
import Foundation
import WidgetKit

/// Where a bytesize:// link from a widget or a Control Center control goes. `bytesize://oauth` is the sign-in
/// sheet's own callback and isn't one of these: it never gets here, and a link that isn't one of the three is ignored.
enum DeepLink: Equatable {
    case today, track, scan

    static func route(for url: URL) -> DeepLink? {
        guard url.scheme?.lowercased() == "bytesize" else { return nil }
        switch url.host()?.lowercased() {
        case "today": return .today
        case "track": return .track
        case "scan": return .scan
        default: return nil
        }
    }
}

extension ShellModel {
    /// The same entry points as the (+) menu: Track Food and Scan Food open their sheet; Today shows the Dashboard
    /// (the caller selects today's date) with nothing else open.
    func apply(_ link: DeepLink) {
        switch link {
        case .today:
            closeSheets()
            select(.dashboard)
        case .track:
            profileOpen = false // Profile would sit in the way
            open(.track)
        case .scan:
            profileOpen = false
            open(.scan)
        }
    }

    /// Profile and the (+) action sheets, whichever is up.
    func closeSheets() {
        activeAction = nil
        profileOpen = false
    }

    var hasSheetUp: Bool { profileOpen || activeAction != nil }
}

/// Reloads the widgets' timelines through WidgetKit.
struct WidgetCenterReloader: WidgetReloader {
    func reloadTimelines() { WidgetCenter.shared.reloadAllTimelines() }
}
