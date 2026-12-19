import SwiftUI
import WidgetKit

@main
struct ByteSizeWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PlaceholderWidget()
    }
}

/// Empty stand-in so the extension builds and embeds; replaced by the real widgets in a later task.
struct PlaceholderWidget: Widget {
    struct Entry: TimelineEntry { let date = Date() }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry() }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry()], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PlaceholderWidget", provider: Provider()) { _ in
            Text("ByteSize")
        }
        .configurationDisplayName("ByteSize")
        .description("Coming soon.")
        .supportedFamilies([.systemSmall])
    }
}
