import Foundation

/// Asks the system to refresh the Home Screen, Lock Screen and Control Center widgets. The app's is WidgetCenter;
/// tests count the calls with a fake.
public protocol WidgetReloader: Sendable {
    func reloadTimelines()
}
