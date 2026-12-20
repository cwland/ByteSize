import AppIntents
import SwiftUI
import WidgetKit

// Control Center / Lock Screen / Action button controls (iOS 18+): one tap opens ByteSize on Track Food or Scan Food,
// the same links the Today widget's buttons use (the app routes bytesize://track and bytesize://scan). The intents
// are in Shared/OpenFoodIntents.swift, built into the app too.

@available(iOS 18.0, *)
struct TrackFoodControl: ControlWidget {
    static let kind = "TrackFoodControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: TrackFoodIntent()) {
                Label("Track Food", systemImage: "magnifyingglass")
            }
        }
        .displayName("Track Food")
        .description("Open ByteSize to search for a food and log it.")
    }
}

@available(iOS 18.0, *)
struct ScanFoodControl: ControlWidget {
    static let kind = "ScanFoodControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: ScanFoodIntent()) {
                Label("Scan Food", systemImage: "barcode.viewfinder")
            }
        }
        .displayName("Scan Food")
        .description("Open ByteSize to scan a barcode.")
    }
}
