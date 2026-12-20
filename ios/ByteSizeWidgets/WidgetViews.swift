import ByteSizeKit
import SwiftUI
import WidgetKit

// The widgets' drawing pieces: colours for each rendering mode, the calorie bar with its range band, the ring and the
// Lock Screen gauge. Every status is also written out in words, and the bar's band edges stay visible as ticks, so
// nothing depends on colour alone (tinted Home Screen and Lock Screen replace the colours).

let todayURL = URL(string: "bytesize://today")!
let trackURL = URL(string: "bytesize://track")!
let scanURL = URL(string: "bytesize://scan")!

extension Color {
    /// A theme hex colour ("#3fbf6a").
    init(widgetHex hex: String) {
        let c = rgba(hex: hex) ?? (1, 0, 1, 1)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

/// The widgets' colours. The extension can't see the theme the person picked in the app (it's kept in the app's own
/// defaults), so full colour uses the default theme's tokens in the phone's light or dark mode. Tinted (`accented`)
/// and Lock Screen (`vibrant`) draw in white with opacities: the system recolours them, and `widgetAccentable()`
/// marks what takes the tint.
struct WidgetTheme {
    enum Look { case full, tinted, vibrant }

    let look: Look
    let dark: Bool
    /// Snapshot renderer only: the colour the tinted Home Screen would give the accented parts.
    var previewTint: Color?

    init(mode: WidgetRenderingMode, dark: Bool, previewTint: Color? = nil) {
        look = mode == .accented ? .tinted : mode == .vibrant ? .vibrant : .full
        self.dark = dark
        self.previewTint = previewTint
    }

    private var palette: Palette { Theme.palette(Theme.defaultTheme, dark: dark) }
    private func token(_ name: String) -> Color { Color(widgetHex: palette[name]) }
    private var isFull: Bool { look == .full }

    var ink: Color { isFull ? token("ink") : .white }
    var muted: Color { isFull ? token("subtle") : .white.opacity(0.65) }
    var track: Color { isFull ? token("line") : .white.opacity(0.2) }
    var container: Color { token("container") }

    /// A coloured element (fill, ring, title): its own colour in full colour, the tint otherwise.
    func accent(_ full: Color) -> Color { isFull ? full : (previewTint ?? .white) }

    var calories: Color { accent(token("success")) }
    var protein: Color { accent(token("info")) }
    var fiber: Color { accent(token("warning")) }
    /// Not a theme token: the water colour from the approved mockup.
    var water: Color { accent(Color(widgetHex: dark ? "#4ad1e0" : "#0e98a8")) }

    /// The calorie fill: lighter under the range, full in it, the error colour over it.
    func calorieFill(_ status: StatStatus?) -> Color {
        guard isFull else { return previewTint ?? .white }
        switch status {
        case .below: return token("success").opacity(0.45)
        case .within, nil: return token("success")
        case .above: return token("error")
        }
    }

    var bandFill: Color { isFull ? token("success").opacity(0.16) : .white.opacity(0.25) }
    var bandEdge: Color { accent(token("success")) }

    var buttonFill: Color { isFull ? token("success-subtle") : .white.opacity(0.15) }
    var buttonText: Color { isFull ? (dark ? token("success") : token("ink")) : accent(.white) }
}

// MARK: - Calorie bar

/// Where the bar's right end is: past the range's top (or bottom, without a top) with room to show going over.
func calorieScale(eaten: Double, min: Double?, max: Double?) -> Double {
    let top = max ?? min.map { $0 * 1.33 } ?? eaten
    return Swift.max(top * 1.15, eaten * 1.05, 1)
}

/// The eaten bar over the range band, with the band's edges drawn as ticks taller than the bar.
struct RangeBar: View {
    let eaten: Double
    let min: Double?
    let max: Double?
    let status: StatStatus?
    let theme: WidgetTheme
    var height: CGFloat = 9

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let scale = calorieScale(eaten: eaten, min: min, max: max)
            let x = { (v: Double) in CGFloat(Swift.min(v / scale, 1)) * w }
            ZStack(alignment: .leading) {
                Capsule().fill(theme.track).frame(height: height)
                if let lo = min {
                    let hi = max ?? scale
                    Rectangle().fill(theme.bandFill)
                        .frame(width: Swift.max(x(hi) - x(lo), 0), height: height)
                        .offset(x: x(lo))
                }
                if eaten > 0 {
                    Capsule().fill(theme.calorieFill(status))
                        .frame(width: Swift.max(x(eaten), height), height: height)
                        .widgetAccentable()
                }
                let edges = [min, max].compactMap { $0 }
                ForEach(edges.indices, id: \.self) { i in
                    Rectangle().fill(theme.bandEdge)
                        .frame(width: 1.5, height: height + 6)
                        .offset(x: x(edges[i]) - 0.75)
                        .widgetAccentable()
                }
            }
            .frame(height: height + 6)
        }
        .frame(height: height + 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Rings

/// A full-circle progress ring starting at the top.
struct Ring: View {
    let fraction: Double
    let color: Color
    let track: Color
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            if fraction > 0 {
                Circle().trim(from: 0, to: Swift.min(fraction, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// The Lock Screen gauge: a 270° arc open at the bottom, with the value and its word inside.
struct ArcGauge<Label: View>: View {
    let fraction: Double
    let theme: WidgetTheme
    var lineWidth: CGFloat = 5
    @ViewBuilder let label: () -> Label

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(theme.track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(135))
            if fraction > 0 {
                Circle().trim(from: 0, to: 0.75 * Swift.min(fraction, 1))
                    .stroke(theme.accent(theme.ink), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .widgetAccentable()
            }
            label()
        }
        .padding(lineWidth / 2 + 4)
    }
}

// MARK: - Shared text bits

/// The small caps title at the top of a Home Screen widget, with the "as of" time at the right when stale.
struct WidgetHeader: View {
    let title: String
    let color: Color
    let trailing: String?
    let theme: WidgetTheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(color)
                .widgetAccentable()
                .fixedSize()
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

/// The signed-out face: no numbers, just what to do.
struct SignInPrompt: View {
    let theme: WidgetTheme
    var size: CGFloat = 13
    var alignment: TextAlignment = .center

    var body: some View {
        Text("Open ByteSize to sign in")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(alignment)
            .minimumScaleFactor(0.7)
    }
}

/// What a widget shows from an entry: the numbers (with the "as of" text when they're the saved ones), or nothing.
struct WidgetFigures {
    let stats: TodayStats
    /// "as of 8:50" when the numbers are the last saved ones
    let asOf: String?
    /// "8:50" / "Fri": the same, for the Lock Screen gauges
    let asOfShort: String?
    let timeZone: TimeZone
    /// The entry's moment (a midnight entry counts the shot down from the new day)
    let now: Date

    init?(_ entry: TodayEntry) {
        switch entry.state {
        case .fresh(let s): stats = s; asOf = nil; asOfShort = nil
        case .stale(let s, let at):
            stats = s
            asOf = asOfText(at, now: entry.date, timeZone: entry.timeZone)
            asOfShort = asOfShortText(at, now: entry.date, timeZone: entry.timeZone)
        case .signedOut: return nil
        }
        timeZone = entry.timeZone
        now = entry.date
    }

    var hasPlan: Bool { stats.calories.min != nil || stats.calories.max != nil }

    /// "260 to go" / "In range" / "120 over" / "No plan yet"
    var calorieStatus: String {
        guard hasPlan else { return "No plan yet" }
        let h = caloriesHeadline(stats)
        return h.small.isEmpty ? h.big : "\(h.big) \(h.small)"
    }

    /// "Sat 19" for the stats' day
    var dayText: String {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = timeZone
        parse.dateFormat = "yyyy-MM-dd"
        guard let d = parse.date(from: stats.day) else { return "" }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US_POSIX")
        out.timeZone = timeZone
        out.dateFormat = "EEE d"
        return out.string(from: d)
    }

    var imperial: Bool { stats.units != "metric" }
}

/// How far a nutrient is along its goal (0 without one).
func gaugeFraction(_ g: StatsGauge) -> Double {
    guard let target = g.min ?? g.max, target > 0 else { return 0 }
    return g.value / target
}

/// "18 g to range" / "In range" / "12 g over" / "No goal yet"
func gaugeStatus(_ g: StatsGauge, unit: String = "g") -> String {
    if let max = g.max, g.value > max { return "\(groupedText(g.value - max)) \(unit) over" }
    guard let min = g.min else { return g.max == nil ? "No goal yet" : "In range" }
    return g.value < min ? "\(groupedText(min - g.value)) \(unit) to range" : "In range"
}

/// "92/110 g"; water in fl oz for imperial accounts ("48/80 oz").
func shortGaugeText(_ g: StatsGauge, water: Bool = false, imperial: Bool = true) -> String {
    let k = water && imperial ? 1 / Units.mlPerFlOz : 1
    let unit = water ? (imperial ? "oz" : "ml") : "g"
    let v = groupedText(g.value * k)
    guard let target = g.min ?? g.max else { return "\(v) \(unit)" }
    return "\(v)/\(groupedText(target * k)) \(unit)"
}
