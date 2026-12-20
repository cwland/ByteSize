import ByteSizeKit
import SwiftUI
import WidgetKit

/// Calories to go today against the range: Home Screen small and Lock Screen circular.
struct CaloriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CaloriesWidget", provider: TodayProvider()) { entry in
            CaloriesEntryView(entry: entry)
        }
        .configurationDisplayName("Calories")
        .description("Calories to go today, with your range.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct CaloriesEntryView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WidgetTheme(mode: mode, dark: scheme == .dark)
        CaloriesView(entry: entry, family: family, theme: theme)
            .widgetURL(todayURL)
            .containerBackground(for: .widget) { WidgetBackground(family: family, theme: theme) }
    }
}

struct CaloriesView: View {
    let entry: TodayEntry
    let family: WidgetFamily
    let theme: WidgetTheme

    var body: some View {
        if family == .accessoryCircular { circular } else { small }
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            let figures = WidgetFigures(entry)
            WidgetHeader(title: "CALORIES", color: theme.calories, trailing: figures?.asOf, theme: theme)
            if let f = figures {
                Spacer(minLength: 2)
                let c = f.stats.calories
                if f.hasPlan {
                    let h = caloriesHeadline(f.stats)
                    Text(h.big)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(smallWord(h.small, status: c.status))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    RangeBar(eaten: c.eaten, min: c.min, max: c.max, status: c.status, theme: theme)
                    Spacer(minLength: 4)
                    Text(eatenOfText(f.stats))
                        .font(.system(size: 11))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(groupedText(c.eaten))
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("eaten")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.muted)
                    Spacer(minLength: 4)
                    Text("No plan yet")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.ink)
                }
            } else {
                Spacer(minLength: 0)
                SignInPrompt(theme: theme, size: 15, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// "to go · under range" (as the mockup), "over", or nothing under "In range"
    private func smallWord(_ word: String, status: StatStatus?) -> String {
        word == "to go" && status == .below ? "to go · under range" : word.isEmpty ? " " : word
    }

    // MARK: Lock Screen

    private var circular: some View {
        Group {
            if let f = WidgetFigures(entry) {
                let c = f.stats.calories
                let target = c.min ?? c.max
                ArcGauge(fraction: target.map { c.eaten / $0 } ?? 0, theme: theme) {
                    let h = caloriesHeadline(f.stats)
                    // In range: the eaten number with "In range" under it (the big word doesn't fit inside the arc)
                    let inRange = f.hasPlan && h.small.isEmpty
                    CircularLabel(big: f.hasPlan && !inRange ? h.big : groupedText(c.eaten),
                                  small: !f.hasPlan ? "No plan yet" : inRange ? h.big : h.small,
                                  asOfShort: f.asOfShort, theme: theme)
                }
            } else {
                SignInPrompt(theme: theme, size: 10).padding(6)
            }
        }
    }
}

/// The value and its word inside a Lock Screen gauge. When the numbers are the saved ones the word gives way to a clock
/// glyph and the short "as of" ("8:50", or "Fri" from another day), legible at Lock Screen size.
struct CircularLabel: View {
    let big: String
    let small: String
    let asOfShort: String?
    let theme: WidgetTheme

    var body: some View {
        VStack(spacing: 0) {
            Text(big)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(theme.ink)
                .minimumScaleFactor(0.6)
            Group {
                if let asOfShort {
                    HStack(spacing: 1.5) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 8, weight: .semibold))
                        Text(asOfShort)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("as of \(asOfShort)")
                } else if !small.isEmpty {
                    Text(small)
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(theme.muted)
            .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .frame(maxWidth: 48)
    }
}

/// The widget's container background: the theme's card colour on the Home Screen, the system's soft disc or rounded
/// rectangle on the Lock Screen.
struct WidgetBackground: View {
    let family: WidgetFamily
    let theme: WidgetTheme

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular: AccessoryWidgetBackground()
        case .accessoryInline: Color.clear
        default: theme.container
        }
    }
}

#Preview("Calories small", as: .systemSmall) {
    CaloriesWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}

#Preview("Calories circular", as: .accessoryCircular) {
    CaloriesWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}
