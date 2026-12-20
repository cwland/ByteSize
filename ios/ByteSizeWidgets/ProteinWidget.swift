import ByteSizeKit
import SwiftUI
import WidgetKit

/// Protein against its goal: Home Screen small and Lock Screen circular.
struct ProteinWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ProteinWidget", provider: TodayProvider()) { entry in
            ProteinEntryView(entry: entry)
        }
        .configurationDisplayName("Protein")
        .description("Protein today against your goal.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct ProteinEntryView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WidgetTheme(mode: mode, dark: scheme == .dark)
        ProteinView(entry: entry, family: family, theme: theme)
            .widgetURL(todayURL)
            .containerBackground(for: .widget) { WidgetBackground(family: family, theme: theme) }
    }
}

struct ProteinView: View {
    let entry: TodayEntry
    let family: WidgetFamily
    let theme: WidgetTheme

    var body: some View {
        if family == .accessoryCircular { circular } else { small }
    }

    private var small: some View {
        VStack(spacing: 0) {
            let figures = WidgetFigures(entry)
            WidgetHeader(title: "PROTEIN", color: theme.protein, trailing: figures?.asOf, theme: theme)
            if let f = figures {
                let p = f.stats.protein_g
                Spacer(minLength: 2)
                ZStack {
                    Ring(fraction: gaugeFraction(p), color: theme.protein, track: theme.track, lineWidth: 8)
                    VStack(spacing: 0) {
                        Text(groupedText(p.value))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(p.min.map { "of \(groupedText($0)) g" } ?? "g")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 12)
                }
                .frame(width: 80, height: 80)
                Spacer(minLength: 2)
                Text(gaugeStatus(p))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Spacer(minLength: 0)
                SignInPrompt(theme: theme, size: 15, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var circular: some View {
        Group {
            if let f = WidgetFigures(entry) {
                let p = f.stats.protein_g
                ArcGauge(fraction: gaugeFraction(p), theme: theme) {
                    CircularLabel(big: "\(groupedText(p.value))g", small: circularWord(p), asOfShort: f.asOfShort, theme: theme)
                }
            } else {
                SignInPrompt(theme: theme, size: 10).padding(6)
            }
        }
    }
}

/// Under the grams: "protein" until the goal, then "in range", or "above" past a top (more protein is fine, so no alarm).
private func circularWord(_ g: StatsGauge) -> String {
    if let max = g.max, g.value > max { return "above" }
    if let min = g.min { return g.value >= min ? "in range" : "protein" }
    return g.max != nil ? "in range" : "protein"
}

#Preview("Protein small", as: .systemSmall) {
    ProteinWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}

#Preview("Protein circular", as: .accessoryCircular) {
    ProteinWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}
