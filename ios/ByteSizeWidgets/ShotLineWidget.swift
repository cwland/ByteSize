import ByteSizeKit
import SwiftUI
import WidgetKit

/// The Lock Screen line above the clock: the next GLP-1 shot, or calories to go when there's no shot (GLP-1 off).
struct ShotLineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShotLineWidget", provider: TodayProvider()) { entry in
            ShotLineEntryView(entry: entry)
        }
        .configurationDisplayName("Shot line")
        .description("When your next shot is due, or calories to go.")
        .supportedFamilies([.accessoryInline])
    }
}

struct ShotLineEntryView: View {
    let entry: TodayEntry

    var body: some View {
        ShotLineView(entry: entry)
            .widgetURL(todayURL)
            .containerBackground(for: .widget) { Color.clear }
    }
}

struct ShotLineView: View {
    let entry: TodayEntry

    var body: some View {
        if let f = WidgetFigures(entry) {
            let line = shotLine(f.stats.nextShot, now: f.now, timeZone: f.timeZone)
            let symbol = line == nil ? "fork.knife" : "syringe"
            let words = line ?? inlineCalories(f)
            // The longest that fits: with the "as of" time when stale, else without it.
            ViewThatFits {
                if let asOf = f.asOf {
                    Label("\(words) · \(asOf)", systemImage: symbol)
                    // "Mon · 2 days · as of 8:50": the syringe says it's the shot
                    Label("\(words.replacingOccurrences(of: "Shot due ", with: "")) · \(asOf)", systemImage: symbol)
                }
                Label(words, systemImage: symbol)
                if line == nil, !f.hasPlan { Label("\(groupedText(f.stats.calories.eaten)) cal eaten", systemImage: symbol) }
            }
        } else {
            Label("Open ByteSize to sign in", systemImage: "person.crop.circle")
        }
    }

    /// "260 cal to go" / "120 cal over" / "1,640 cal · In range" / "1,240 cal eaten · No plan yet"
    private func inlineCalories(_ f: WidgetFigures) -> String {
        let c = f.stats.calories
        guard f.hasPlan else { return "\(groupedText(c.eaten)) cal eaten · No plan yet" }
        let h = caloriesHeadline(f.stats)
        return h.small.isEmpty ? "\(groupedText(c.eaten)) cal · \(h.big)" : "\(h.big) cal \(h.small)"
    }
}

#Preview("Shot line", as: .accessoryInline) {
    ShotLineWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}
