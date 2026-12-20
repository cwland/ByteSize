import SwiftUI
import WidgetKit

@main
struct ByteSizeWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CaloriesWidget()
        ProteinWidget()
        TodayWidget()
        ShotLineWidget()
        if #available(iOS 18, *) {
            TrackFoodControl()
            ScanFoodControl()
        }
    }
}
