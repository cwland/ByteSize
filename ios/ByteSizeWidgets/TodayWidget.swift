import ByteSizeKit
import SwiftUI
import WidgetKit

/// Today at a glance: Home Screen medium (calories, bar, protein/fiber/water, Track Food and Scan Food) and Lock Screen
/// rectangular.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: TodayProvider()) { entry in
            TodayEntryView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Calories, protein, fiber and water today, with Track Food and Scan Food.")
        .supportedFamilies([.systemMedium, .accessoryRectangular])
    }
}

struct TodayEntryView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WidgetTheme(mode: mode, dark: scheme == .dark)
        TodayView(entry: entry, family: family, theme: theme)
            .widgetURL(todayURL)
            .containerBackground(for: .widget) { WidgetBackground(family: family, theme: theme) }
    }
}

struct TodayView: View {
    let entry: TodayEntry
    let family: WidgetFamily
    let theme: WidgetTheme

    var body: some View {
        if family == .accessoryRectangular { rectangular } else { medium }
    }

    // MARK: Home Screen

    private var medium: some View {
        HStack(spacing: 12) {
            let figures = WidgetFigures(entry)
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeader(title: "TODAY", color: theme.calories, trailing: figures?.asOf ?? figures?.dayText, theme: theme)
                if let f = figures {
                    let c = f.stats.calories
                    Spacer(minLength: 2)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(groupedText(c.eaten))
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("cal")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.muted)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(f.calorieStatus)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    if f.hasPlan {
                        RangeBar(eaten: c.eaten, min: c.min, max: c.max, status: c.status, theme: theme, height: 8)
                            .padding(.top, 3)
                    }
                    Spacer(minLength: 4)
                    HStack(alignment: .top, spacing: 4) {
                        MiniGauge(name: "Protein", gauge: f.stats.protein_g, color: theme.protein, text: shortGaugeText(f.stats.protein_g), theme: theme)
                        MiniGauge(name: "Fiber", gauge: f.stats.fiber_g, color: theme.fiber, text: shortGaugeText(f.stats.fiber_g), theme: theme)
                        MiniGauge(name: "Water", gauge: f.stats.water_ml, color: theme.water,
                                  text: shortGaugeText(f.stats.water_ml, water: true, imperial: f.imperial), theme: theme)
                    }
                } else {
                    Spacer(minLength: 0)
                    SignInPrompt(theme: theme, size: 15, alignment: .leading)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if figures != nil {
                Rectangle().fill(theme.track).frame(width: 1)
                VStack(spacing: 8) {
                    FoodButton(title: "Track Food", symbol: "magnifyingglass", url: trackURL, theme: theme)
                    FoodButton(title: "Scan Food", symbol: "barcode.viewfinder", url: scanURL, theme: theme)
                }
                .frame(width: 74)
            }
        }
    }

    // MARK: Lock Screen

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let f = WidgetFigures(entry) {
                Text(f.asOf.map { "ByteSize · \($0)" } ?? "ByteSize · today")
                    .font(.footnote.weight(.bold))
                    .widgetAccentable()
                Text("\(groupedText(f.stats.calories.eaten)) cal · \(f.calorieStatus)")
                    .font(.subheadline.weight(.medium))
                Text("Protein \(gramsOfText(f.stats.protein_g))")
                    .font(.footnote)
                    .foregroundStyle(theme.muted)
            } else {
                Text("ByteSize")
                    .font(.footnote.weight(.bold))
                    .widgetAccentable()
                Text("Open ByteSize to sign in")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
            }
        }
        .foregroundStyle(theme.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }
}

/// A small ring with its name and "92/110 g" under it.
private struct MiniGauge: View {
    let name: String
    let gauge: StatsGauge
    let color: Color
    let text: String
    let theme: WidgetTheme

    var body: some View {
        VStack(spacing: 1) {
            Ring(fraction: gaugeFraction(gauge), color: color, track: theme.track, lineWidth: 5)
                .frame(width: 30, height: 30)
                .padding(.bottom, 1)
            Text(name)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.ink)
            Text(text)
                .font(.system(size: 9.5))
                .foregroundStyle(theme.muted)
                .minimumScaleFactor(0.7)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
}

/// Track Food / Scan Food: opens the app there (routing them is the app's job).
private struct FoodButton: View {
    let title: String
    let symbol: String
    let url: URL
    let theme: WidgetTheme

    var body: some View {
        Link(destination: url) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.accent(theme.calories))
                    .widgetAccentable()
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.buttonText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.buttonFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

#Preview("Today medium", as: .systemMedium) {
    TodayWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}

#Preview("Today rectangular", as: .accessoryRectangular) {
    TodayWidget()
} timeline: {
    WidgetSamples.all[0].entry
    WidgetSamples.all[1].entry
    WidgetSamples.all[2].entry
    WidgetSamples.all[3].entry
    WidgetSamples.all[4].entry
    WidgetSamples.all[5].entry
}
