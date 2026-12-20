import AppIntents
import Foundation

// What the Control Center / Lock Screen / Action button controls run (iOS 18+). Compiled into both the app and the
// widget extension: `openAppWhenRun` brings the app up, and the result opens the same bytesize:// link the Today
// widget's buttons use, which the app routes (Track Food, Scan Food).

@available(iOS 18.0, *)
struct TrackFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Track Food"
    static let description = IntentDescription("Open ByteSize to search for a food and log it.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "bytesize://track")!))
    }
}

@available(iOS 18.0, *)
struct ScanFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan Food"
    static let description = IntentDescription("Open ByteSize to scan a barcode.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "bytesize://scan")!))
    }
}
