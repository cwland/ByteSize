import ByteSizeKit
import Charts
import SwiftUI

// The seven chart widgets (0.28.0), opt-in from Add widget. The server works out every figure (DashboardModel's
// show… calls); the cards draw them with Swift Charts, as the website draws its own. Each card shows what its model
// holds for the key it is asking for, never an older week's figures under a newer week's name, and says so in words
// (not colour alone): under / in range / above (over, for calories).

// MARK: - Shared

enum CardPhase {
    case loading, needsUpdate, failed(String), ready
}

extension StatsCardModel {
    /// What to show for `key`: the figures once they are in hand, else why not.
    func phase(for key: String) -> CardPhase {
        if value(for: key) != nil { return .ready }
        switch state {
        case .needsUpdate: return .needsUpdate
        case .failed(let message): return .failed(message)
        case .loading, .loaded: return .loading
        }
    }
}

private struct PhaseBody<Content: View>: View {
    let phase: CardPhase
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        switch phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        case .needsUpdate:
            Text("Update your server to use this widget").font(.footnote).foregroundStyle(palette.color("subtle"))
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(palette.color("error"))
        case .ready:
            content
        }
    }
}

private struct ChartHeader: View {
    let title: String
    var trailing: String?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(palette.color("ink")).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing).font(.caption).foregroundStyle(palette.color("subtle"))
            }
        }
    }
}

/// A big figure with its unit, and a line under it.
private struct Headline: View {
    let big: String
    var unit: String?
    var detail: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(big).font(.title.bold()).foregroundStyle(palette.color("ink")).monospacedDigit()
                if let unit { Text(unit).font(.subheadline).foregroundStyle(palette.color("subtle")) }
            }
            if let detail { Text(detail).font(.footnote).foregroundStyle(palette.color("subtle")) }
        }
    }
}

private struct Note: View {
    let text: String
    @Environment(\.palette) private var palette
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(palette.color("subtle")) }
}

/// What a swatch in a legend looks like
private enum Swatch {
    case fill(Color), dashed(Color), line(Color), dot(Color)
}

private struct Legend: View {
    let items: [(Swatch, String)]
    @Environment(\.palette) private var palette

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    swatch(item.0).accessibilityHidden(true)
                    Text(item.1).font(.caption).foregroundStyle(palette.color("subtle"))
                }
            }
        }
    }

    @ViewBuilder private func swatch(_ s: Swatch) -> some View {
        switch s {
        case .fill(let c): RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10)
        case .dashed(let c): RoundedRectangle(cornerRadius: 2).strokeBorder(c, style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])).frame(width: 10, height: 10)
        case .line(let c): Rectangle().fill(c).frame(width: 14, height: 2)
        case .dot(let c): Circle().fill(c).frame(width: 9, height: 9)
        }
    }
}

/// The colour of a day's status: light green under the range, green in it, red over (or blue "above" for a nutrient
/// where more is fine: protein, fiber), the brand colour when there is no range.
private func statusColor(_ status: StatStatus?, moreIsFine: Bool, _ palette: Palette) -> Color {
    switch status {
    case .below: palette.color("success").opacity(0.45)
    case .within: palette.color("success")
    case .above: palette.color(moreIsFine ? "info" : "error")
    case nil: palette.color("brand")
    }
}

private func statusWord(_ status: StatStatus?, overWord: String) -> String {
    switch status {
    case .below: "under"
    case .within: "in range"
    case .above: overWord
    case nil: ""
    }
}

private let weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
private func shortWeekday(_ day: String) -> String { weekdayNames[DayMath.weekday(day)] }

/// "9.1k" for the top of a steps bar, whole numbers below 1,000
private func compactText(_ n: Double) -> String {
    n >= 1000 ? String(format: "%.1fk", n / 1000) : groupedText(n)
}

// MARK: - One bar per day (Nutrients this week, Steps & workouts)

struct DayBar: Identifiable {
    let id: String
    let label: String
    var extra: String?
    let value: Double?
    let valueText: String
    let fill: Color
    let words: String
    let isToday: Bool
}

/// Seven slots: a bar for each day that has a figure, the range as a band behind, a goal as a dashed line across, today
/// as a dashed outline (not finished yet). Tap a day for its figures.
private struct WeekChart: View {
    let bars: [DayBar]
    let top: Double
    var range: StatRange?
    var goal: Double?
    var identifier: String
    @Environment(\.palette) private var palette
    @State private var picked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let picked, let bar = bars.first(where: { $0.id == picked }) {
                Text(bar.words)
                    .font(.caption)
                    .foregroundStyle(palette.color("ink"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.color("pressed")))
                    .accessibilityIdentifier("\(identifier)Callout")
            }
            Chart {
                if let goal {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(palette.color("action"))
                        .lineStyle(StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) {
                            Text(groupedText(goal)).font(.caption2).foregroundStyle(palette.color("action"))
                        }
                }
                ForEach(bars) { bar in
                    if let value = bar.value {
                        BarMark(x: .value("Day", bar.id), y: .value("Amount", value), width: .fixed(22))
                            .foregroundStyle(bar.isToday ? bar.fill.opacity(0.2) : bar.fill)
                            .cornerRadius(4)
                            .annotation(position: .top, spacing: 2) {
                                Text(bar.valueText).font(.caption2).foregroundStyle(palette.color("ink"))
                            }
                            .accessibilityLabel(bar.words)
                    }
                }
            }
            .chartXScale(domain: bars.map(\.id))
            .chartYScale(domain: 0...top)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: bars.map(\.id)) { value in
                    AxisValueLabel {
                        if let id = value.as(String.self), let bar = bars.first(where: { $0.id == id }) {
                            VStack(spacing: 2) {
                                Text(bar.label)
                                    .font(.caption2.weight(bar.isToday ? .bold : .regular))
                                    .foregroundStyle(palette.color(bar.isToday ? "on-primary" : "subtle"))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background { if bar.isToday { Capsule().fill(palette.color("action")) } }
                                if let extra = bar.extra {
                                    Text(extra).font(.caption2).foregroundStyle(palette.color("success"))
                                }
                            }
                        }
                    }
                }
            }
            .chartXSelection(value: $picked)
            .chartBackground { proxy in
                GeometryReader { geo in
                    if let range, let frame = proxy.plotFrame.map({ geo[$0] }),
                       let yMax = proxy.position(forY: range.max), let yMin = proxy.position(forY: range.min) {
                        ZStack {
                            Rectangle().fill(palette.color("success-subtle"))
                                .frame(width: frame.width, height: max(0, yMin - yMax))
                                .position(x: frame.midX, y: frame.minY + (yMax + yMin) / 2)
                            Path { p in
                                for y in [yMax, yMin] {
                                    p.move(to: CGPoint(x: frame.minX, y: frame.minY + y))
                                    p.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + y))
                                }
                            }
                            .stroke(palette.color("success").opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            .chartOverlay { proxy in
                // today so far: a dashed outline around its (faint) bar
                GeometryReader { geo in
                    if let frame = proxy.plotFrame.map({ geo[$0] }) {
                        ForEach(bars.filter { $0.isToday && $0.value != nil }) { bar in
                            if let x = proxy.position(forX: bar.id), let yTop = proxy.position(forY: bar.value ?? 0), let yBase = proxy.position(forY: 0.0) {
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(bar.fill, style: StrokeStyle(lineWidth: 1.4, dash: [3, 2]))
                                    .frame(width: 22, height: max(1, yBase - yTop))
                                    .position(x: frame.minX + x, y: frame.minY + (yTop + yBase) / 2)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .frame(height: bars.contains { $0.extra != nil } ? 200 : 180)
            .accessibilityIdentifier(identifier)
        }
    }
}

// MARK: - 1. Nutrients this week

struct NutrientWeekCard: View {
    let dashboard: DashboardModel
    // The chip picked last is remembered on this device
    @AppStorage("nutrientWeekChip") private var chip = "calories"
    @Environment(\.palette) private var palette

    private var nutrient: String { NutrientWords.chip(chip) == nil ? "calories" : chip }
    private var isLimit: Bool { NutrientWords.isLimit(nutrient) }
    private var key: String { dashboard.nutrientWeekKey(nutrient) }
    private var unit: String { NutrientWords.unit(nutrient) }

    var body: some View {
        let model = dashboard.nutrientWeek
        let week = model.value(for: key)
        Card {
            ChartHeader(title: "Nutrients this week", trailing: week.map { weekRangeText(start: $0.weekStart, end: $0.weekEnd) })
            if let available = model.value?.available, !available.isEmpty { chips(available.map(\.nutrient).filter { NutrientWords.chip($0) != nil }) }
            PhaseBody(phase: model.phase(for: key)) {
                if let week { content(week) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showNutrientWeek(nutrient: nutrient) }
        // a remembered nutrient this person no longer has a range for: the first one they do
        .onChange(of: model.value?.available.map(\.nutrient)) { _, list in
            if let list, let first = list.first, !list.contains(nutrient) { chip = first }
        }
    }

    /// Chips wrap onto more lines; they never scroll sideways
    private func chips(_ list: [String]) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(list, id: \.self) { n in
                let on = n == nutrient
                Button { chip = n } label: {
                    Text(NutrientWords.chip(n) ?? n)
                        .font(.subheadline.weight(on ? .bold : .medium))
                        .foregroundStyle(palette.color(on ? "on-primary" : "ink"))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(palette.color(on ? "action" : "pressed")))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func content(_ w: NutrientWeek) -> some View {
        if w.available.isEmpty {
            Note("Pick a plan to see your ranges")
        } else if w.summary.loggedDays == 0 {
            Note("Nothing logged this week yet")
        } else {
            let overWord = w.moreIsFine ? "above" : "over"
            let today = w.days.first { $0.isToday && $0.logged }
            let rangeText = w.range.map { isLimit ? "Under \(groupedText($0.max)) \(unit)" : "Range \(groupedText($0.min))–\(groupedText($0.max)) \(unit)" }
            Headline(
                big: groupedText(w.summary.avgPerLoggedDay ?? 0),
                unit: "\(unit) avg/day",
                detail: [rangeText, today.map { "today \(groupedText($0.total)) \(unit) so far" }].compactMap { $0 }.joined(separator: " · ")
            )
            WeekChart(bars: bars(w, overWord: overWord), top: top(w), range: w.range, identifier: "nutrientChart")
            Legend(items: (isLimit ? [] : [(.fill(palette.color("success").opacity(0.45)), "Under")]) + [
                (.fill(palette.color("success")), "In range"),
                (.fill(palette.color(w.moreIsFine ? "info" : "error")), w.moreIsFine ? "Above" : "Over"),
                (.dashed(palette.color("success")), "Today so far"),
            ])
            let counts = countsText(w.summary, overWord: overWord)
            if w.range != nil, !counts.isEmpty { Note(counts) }
            if let gaps = NutrientWords.missing(nutrient, w.missing) { Note(gaps) }
        }
    }

    private func top(_ w: NutrientWeek) -> Double {
        max(1, (w.range?.max ?? 0) * 1.18, (w.days.filter(\.logged).map(\.total).max() ?? 0) * 1.15)
    }

    private func bars(_ w: NutrientWeek, overWord: String) -> [DayBar] {
        let name = NutrientWords.chip(nutrient) ?? nutrient
        return w.days.map { d in
            let shown = d.logged && d.day <= w.today
            let word = statusWord(d.status, overWord: overWord)
            let gaps = NutrientWords.missing(nutrient, d.missing).map { ", \($0)" } ?? ""
            return DayBar(
                id: d.day, label: shortWeekday(d.day), value: shown ? d.total : nil,
                valueText: groupedText(d.total),
                fill: statusColor(d.status, moreIsFine: w.moreIsFine, palette),
                words: "\(shortWeekday(d.day)): \(shown ? "\(groupedText(d.total)) \(unit) \(name.lowercased())\(word.isEmpty ? "" : ", \(word)")\(d.isToday ? ", today so far" : "")\(gaps)" : "nothing logged")",
                isToday: d.isToday
            )
        }
    }
}

// MARK: - 2. Weight trend

struct WeightTrendCard: View {
    let dashboard: DashboardModel
    let days: DayStore
    let units: Units
    @Environment(\.palette) private var palette
    @Environment(\.dateLook) private var dateLook
    @State private var pickedDate: Date?

    private var key: String { dashboard.weightTrendKey }

    var body: some View {
        let model = dashboard.weightTrend
        let data = model.value(for: key)
        Card {
            ChartHeader(title: "Weight trend", trailing: "\(DashboardModel.weightTrendWeeks) weeks")
            PhaseBody(phase: model.phase(for: key)) {
                if let data { content(data) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showWeightTrend() }
    }

    @ViewBuilder private func content(_ w: WeightView) -> some View {
        let from = DayMath.add(-7 * DashboardModel.weightTrendWeeks, to: days.selected)
        let points = w.weighIns.filter { $0.day >= from && $0.day <= days.selected }
        if points.count < 2 {
            Note("Log a few weigh-ins to see your trend")
        } else {
            let latest = points[points.count - 1]
            let lost = w.lostKg ?? (points[0].weightKg - latest.weightKg)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(units.weight(kg: latest.weightKg)).font(.title.bold()).foregroundStyle(palette.color("ink")).monospacedDigit()
                    if lost != 0 {
                        Text("\(lost > 0 ? "↓" : "↑") \(units.weight(kg: abs(lost))) since start")
                            .font(.subheadline)
                            .foregroundStyle(palette.color(lost > 0 ? "success" : "subtle"))
                    }
                }
                if let trend = latest.trendKg { Note("Trend \(units.weight(kg: trend))") }
            }
            if let picked = nearest(points) {
                Text("\(DayText.short(picked.day, dateLook)) · \(units.weight(kg: picked.weightKg))" + (picked.trendKg.map { " · trend \(units.weight(kg: $0))" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(palette.color("ink"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.color("pressed")))
                    .accessibilityIdentifier("weightTrendCallout")
            }
            chart(points, goalKg: w.goalKg, from: from)
            if let g = w.goalDate, g.status == "ok" {
                if let e = g.earliest, let l = g.latest {
                    Note("Est. goal date \(goalDateText(earliest: e, latest: l))")
                } else if let d = g.date {
                    Note("Est. goal date \(DayText.short(d, dateLook))")
                }
            }
        }
    }

    private func nearest(_ points: [WeighIn]) -> WeighIn? {
        guard let pickedDate else { return nil }
        return points.min { abs(DayText.date($0.day).timeIntervalSince(pickedDate)) < abs(DayText.date($1.day).timeIntervalSince(pickedDate)) }
    }

    private func chart(_ points: [WeighIn], goalKg: Double?, from: String) -> some View {
        let values = points.flatMap { [$0.weightKg, $0.trendKg ?? $0.weightKg] } + (goalKg.map { [$0] } ?? [])
        let low = units.weightValue(kg: values.min() ?? 0) - 1
        let high = units.weightValue(kg: values.max() ?? 0) + 1
        return Chart {
            ForEach(points, id: \.day) { p in
                if let trend = p.trendKg {
                    LineMark(x: .value("Day", DayText.date(p.day)), y: .value("Trend", units.weightValue(kg: trend)), series: .value("Series", "trend"))
                        .foregroundStyle(palette.color("primary"))
                        .interpolationMethod(.catmullRom)
                }
            }
            ForEach(points, id: \.day) { p in
                PointMark(x: .value("Day", DayText.date(p.day)), y: .value("Weight", units.weightValue(kg: p.weightKg)))
                    .foregroundStyle(palette.color("subtle"))
                    .symbolSize(30)
                    .accessibilityLabel("\(DayText.short(p.day, dateLook))")
                    .accessibilityValue(units.weight(kg: p.weightKg))
            }
            if let goalKg {
                RuleMark(y: .value("Goal", units.weightValue(kg: goalKg)))
                    .foregroundStyle(palette.color("success"))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text("Goal").font(.caption2).foregroundStyle(palette.color("success"))
                    }
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(domain: DayText.date(from)...DayText.date(days.selected))
        .chartXSelection(value: $pickedDate)
        .frame(height: 190)
        .accessibilityIdentifier("weightTrendChart")
    }
}

// MARK: - 3. Eating vs the scale

struct EatingVsScaleCard: View {
    let dashboard: DashboardModel
    let units: Units
    @Environment(\.palette) private var palette
    @Environment(\.dateLook) private var dateLook
    @State private var picked: String?

    private var key: String { dashboard.eatingVsScaleKey }

    var body: some View {
        let model = dashboard.eatingVsScale
        let data = model.value(for: key)
        Card {
            ChartHeader(title: "Eating vs the scale", trailing: "\(DashboardModel.eatingWeeks) weeks")
            PhaseBody(phase: model.phase(for: key)) {
                if let data { content(data) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showEatingVsScale() }
    }

    /// One week as the chart has it
    private struct Week: Identifiable {
        let trend: WeeklyTrend
        let kg: Double?
        var id: String { trend.start }
        var calories: Double? { trend.avg?.calories }
    }

    private func weeks(_ d: EatingScale) -> [Week] {
        d.weeks.map { w in
            let ins = d.weighIns.filter { $0.day >= w.start && $0.day <= w.end }
            return Week(trend: w, kg: ins.isEmpty ? nil : ins.map(\.weightKg).reduce(0, +) / Double(ins.count))
        }
    }

    private func color(_ s: StatStatus?) -> Color { statusColor(s, moreIsFine: false, palette) }

    private func words(_ w: Week) -> String {
        let status = w.trend.status?.calories
        let tail = status.map { " · \(statusWord($0, overWord: "over"))" } ?? ""
        let calories = w.calories.map { "\(groupedText($0)) cal/day avg\(tail)" } ?? "nothing logged"
        return "\(weekRangeText(start: w.trend.start, end: w.trend.end)): \(calories)" + (w.kg.map { " · \(units.weight(kg: $0))" } ?? "")
    }

    @ViewBuilder private func content(_ d: EatingScale) -> some View {
        let all = weeks(d)
        let withCals = all.compactMap(\.calories)
        if withCals.isEmpty {
            Note("Nothing logged in the last \(DashboardModel.eatingWeeks) weeks")
        } else {
            let avg = withCals.reduce(0, +) / Double(withCals.count)
            let kgs = all.compactMap(\.kg)
            let change = kgs.count >= 2 ? kgs[0] - kgs[kgs.count - 1] : nil
            let judged = all.filter { $0.trend.status?.calories != nil }
            let inRange = judged.filter { $0.trend.status?.calories == .within }.count
            Headline(
                big: "\(groupedText(avg)) avg cal/day",
                detail: change.map { "Weight \($0 > 0 ? "↓ " : $0 < 0 ? "↑ " : "")\(units.weight(kg: abs($0))) over the same weeks" }
            )
            if let picked, let w = all.first(where: { $0.id == picked }) {
                Text(words(w))
                    .font(.caption)
                    .foregroundStyle(palette.color("ink"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.color("pressed")))
                    .accessibilityIdentifier("eatingCallout")
            }
            chart(all, top: Double(weekScaleTop(withCals.map { Int($0.rounded()) }, range: nil)))
            axisLabels(all)
            Legend(items: [
                (.fill(palette.color("success").opacity(0.45)), "Under"),
                (.fill(palette.color("success")), "In range"),
                (.fill(palette.color("error")), "Over"),
                (.line(palette.color("info")), "Avg weight (line)"),
            ])
            if !judged.isEmpty { Note("\(inRange) of \(judged.count) weeks in your calorie range") }
        }
    }

    private func chart(_ all: [Week], top: Double) -> some View {
        let kgs = all.compactMap(\.kg).map { units.weightValue(kg: $0) }
        let lo = kgs.min() ?? 0
        let hi = kgs.max() ?? 0
        // the weight line has its own scale, laid over the bars
        func scaled(_ kg: Double) -> Double {
            let v = units.weightValue(kg: kg)
            return hi == lo ? top * 0.55 : top * (0.3 + 0.6 * (v - lo) / (hi - lo))
        }
        return Chart {
            ForEach(all) { w in
                if let c = w.calories {
                    BarMark(x: .value("Week", w.id), y: .value("Calories", c), width: .fixed(16))
                        .foregroundStyle(color(w.trend.status?.calories))
                        .cornerRadius(3)
                        .accessibilityLabel(words(w))
                }
            }
            ForEach(all) { w in
                if let kg = w.kg {
                    LineMark(x: .value("Week", w.id), y: .value("Weight", scaled(kg)), series: .value("Series", "weight"))
                        .foregroundStyle(palette.color("info"))
                        .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Week", w.id), y: .value("Weight", scaled(kg)))
                        .foregroundStyle(palette.color("info"))
                        .symbolSize(24)
                }
            }
        }
        .chartXScale(domain: all.map(\.id))
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis(.hidden)
        .chartXSelection(value: $picked)
        .frame(height: 150)
        .accessibilityIdentifier("eatingChart")
    }

    /// The first week's start and "This wk" (or the newest week's start on a past day), under the bars (a label for every
    /// week would run together)
    private func axisLabels(_ all: [Week]) -> some View {
        HStack {
            Text(all.first.map { DayText.short($0.id, dateLook) } ?? "")
            Spacer()
            Text(all.last.flatMap { dashboard.eatingNewestLabel($0.trend) }.map { DayText.short($0, dateLook) } ?? "This wk")
        }
        .font(.caption2)
        .foregroundStyle(palette.color("muted"))
        .accessibilityHidden(true)
    }
}

// MARK: - 4. Your shot cycle

struct ShotCycleCard: View {
    let dashboard: DashboardModel
    let days: DayStore
    @Environment(\.palette) private var palette
    @Environment(\.dateLook) private var dateLook
    @State private var picked: String?

    private var key: String { dashboard.shotCycleKey }
    private static let effects = ["nausea", "low_appetite", "fatigue", "constipation", "diarrhea", "heartburn", "headache"]

    private static func effectName(_ e: String) -> String { (e.prefix(1).uppercased() + e.dropFirst()).replacingOccurrences(of: "_", with: " ") }
    private static func dayName(_ offset: Int) -> String { offset == 0 ? "shot day" : "day +\(offset)" }
    private static func slot(_ offset: Int) -> String { offset == 0 ? "Shot" : "+\(offset)" }

    var body: some View {
        let model = dashboard.shotCycle
        let data = model.value(for: key)
        Card {
            ChartHeader(title: "Your shot cycle", trailing: "last 12 weeks")
            PhaseBody(phase: model.phase(for: key)) {
                if let data { content(data) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showShotCycle() }
    }

    @ViewBuilder private func content(_ a: AfterInjection) -> some View {
        let withCals = a.days.filter { $0.avgCalories != nil }
        let lowest = withCals.min { ($0.avgCalories ?? 0) < ($1.avgCalories ?? 0) }
        let highest = withCals.max { ($0.avgCalories ?? 0) < ($1.avgCalories ?? 0) }
        if !a.enough || lowest == nil || highest == nil {
            Note("Log two or more shots to see your cycle")
        } else if let lowest, let highest {
            let rows = strongest(a)
            VStack(alignment: .leading, spacing: 2) {
                Text("Lowest: \(Self.dayName(lowest.offset)) · \(groupedText(lowest.avgCalories ?? 0)) avg")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(palette.color("ink"))
                Note("Highest: \(Self.dayName(highest.offset)) · \(groupedText(highest.avgCalories ?? 0)) avg")
            }
            if let picked, let offset = (0...6).first(where: { Self.slot($0) == picked }) {
                Text(describe(offset, a, rows))
                    .font(.caption)
                    .foregroundStyle(palette.color("ink"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.color("pressed")))
                    .accessibilityIdentifier("shotCycleCallout")
            }
            chart(a, rows: rows)
            if !rows.isEmpty {
                Legend(items: [(.dot(palette.color("side-effect")), "Side effect (bigger = stronger)")])
            }
            if let next = a.nextShot {
                Note("\(next < days.today ? "Shot overdue since" : "Next shot") \(DayText.short(next, dateLook))")
            }
        }
    }

    /// The side effects reported on any day, strongest overall first (at most three rows)
    private func strongest(_ a: AfterInjection) -> [String] {
        let totals = Self.effects.map { e in (e, (a.sideEffects ?? []).reduce(0) { $0 + ($1[e] ?? 0) }) }
        return Array(totals.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(3).map(\.0))
    }

    private func value(_ a: AfterInjection, _ offset: Int, _ effect: String) -> Double {
        guard let list = a.sideEffects, list.indices.contains(offset) else { return 0 }
        return list[offset][effect] ?? 0
    }

    private func describe(_ offset: Int, _ a: AfterInjection, _ rows: [String]) -> String {
        let cals = a.days.first { $0.offset == offset }?.avgCalories
        let fx = rows.filter { value(a, offset, $0) > 0 }.map { Self.effectName($0).lowercased() }
        let head = offset == 0 ? "Shot day" : "Day +\(offset)"
        return "\(head): \(cals.map { "\(groupedText($0)) cal avg" } ?? "no data")" + (fx.isEmpty ? "" : " · \(fx.joined(separator: ", "))")
    }

    private func chart(_ a: AfterInjection, rows: [String]) -> some View {
        let calTop = Double(max(1000, Int((a.days.compactMap(\.avgCalories).max() ?? 0).rounded()))) * 1.15
        let step = calTop * 0.16
        let rowY = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element, -step * Double($0.offset + 1)) })
        let bottom = -step * (Double(rows.count) + 0.6)
        return Chart {
            ForEach(0...6, id: \.self) { offset in
                if let c = a.days.first(where: { $0.offset == offset })?.avgCalories {
                    BarMark(x: .value("Day", Self.slot(offset)), y: .value("Calories", c), width: .fixed(24))
                        .foregroundStyle(palette.color("brand"))
                        .cornerRadius(4)
                        .annotation(position: .top, spacing: 2) { Text(groupedText(c)).font(.caption2).foregroundStyle(palette.color("ink")) }
                        .accessibilityLabel(describe(offset, a, rows))
                }
                ForEach(rows, id: \.self) { effect in
                    let v = value(a, offset, effect)
                    PointMark(x: .value("Day", Self.slot(offset)), y: .value("Effect", rowY[effect] ?? 0))
                        .foregroundStyle(v > 0 ? palette.color("side-effect").opacity(min(1, 0.5 + v * 0.17)) : palette.color("line"))
                        .symbolSize(v > 0 ? pow(2 * (3 + v * 1.6), 2) : 16)
                        .accessibilityHidden(true)
                }
            }
            RuleMark(y: .value("Base", 0)).foregroundStyle(palette.color("line")).lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: (0...6).map(Self.slot))
        .chartYScale(domain: bottom...calTop)
        .chartYAxis {
            AxisMarks(position: .leading, values: rows.compactMap { rowY[$0] }) { value in
                AxisValueLabel(horizontalSpacing: 4) {
                    if let y = value.as(Double.self), let effect = rows.first(where: { rowY[$0] == y }) {
                        Text(Self.effectName(effect)).font(.caption2).foregroundStyle(palette.color("muted"))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: (0...6).map(Self.slot)) { value in
                AxisValueLabel {
                    if let s = value.as(String.self) {
                        Text(s)
                            .font(.caption2.weight(s == "Shot" ? .bold : .regular))
                            .foregroundStyle(palette.color(s == "Shot" ? "on-primary" : "subtle"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background { if s == "Shot" { Capsule().fill(palette.color("action")) } }
                    }
                }
            }
        }
        .chartXSelection(value: $picked)
        .frame(height: 170 + CGFloat(rows.count) * 22)
        .accessibilityIdentifier("shotCycleChart")
    }
}

// MARK: - 5. Month calendar

struct CaloriesMonthCard: View {
    let dashboard: DashboardModel
    let days: DayStore
    @Environment(\.palette) private var palette

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let heads = ["Su", "M", "T", "W", "Th", "F", "Sa"]
    private var key: String { dashboard.caloriesMonthKey }

    /// The month's name: from what the server answered once it has, else from the asked key
    private func monthName(_ month: String) -> String {
        let m = Int(month.suffix(2)) ?? 1
        return Self.months[min(max(m, 1), 12) - 1]
    }

    var body: some View {
        let model = dashboard.caloriesMonth
        let month = model.value(for: key)
        Card {
            ChartHeader(title: monthName(month?.month ?? key), trailing: "calories by day")
            PhaseBody(phase: model.phase(for: key)) {
                if let month { content(month) }
            }
        }
        // the card's name, whatever month its heading says (as the website's)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Month calendar")
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showCaloriesMonth() }
    }

    private func word(_ d: CaloriesMonth.Day) -> String {
        if d.future { return "future" }
        if !d.logged { return "not logged" }
        switch d.status {
        case .below: return "under"
        case .within: return "in range"
        case .above: return "over"
        case nil: return "logged"
        }
    }

    @ViewBuilder private func content(_ m: CaloriesMonth) -> some View {
        let s = m.summary
        let lead = (DayMath.weekday(m.days.first?.day ?? "\(m.month)-01") - days.weekStart + 7) % 7
        Headline(
            big: "\(s.inRange)", unit: s.inRange == 1 ? "day in range" : "days in range",
            detail: s.daysSoFar == 1 ? "1 day so far" : "\(s.daysSoFar) days so far"
        )
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Text(Self.heads[(days.weekStart + i) % 7]).font(.caption2).foregroundStyle(palette.color("subtle")).accessibilityHidden(true)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1).accessibilityHidden(true) }
            ForEach(m.days) { d in square(d, today: m.today, month: m.month) }
        }
        Legend(items: [
            (.fill(palette.color("success").opacity(0.45)), "Under"),
            (.fill(palette.color("success")), "In range"),
            (.fill(palette.color("error")), "Over"),
            (.dashed(palette.color("muted")), "Not logged"),
        ])
        let counts = [(s.inRange, "in range"), (s.under, "under"), (s.over, "over"), (s.notLogged, "not logged")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
        if !counts.isEmpty { Note("\(counts) · tap a day to open its log") }
    }

    private func square(_ d: CaloriesMonth.Day, today: String, month: String) -> some View {
        let n = Int(d.day.suffix(2)) ?? 0
        let isToday = d.day == today
        let selected = d.day == days.selected
        let status = d.logged ? d.status : nil
        let fill: Color = !d.logged || d.future ? .clear : (status == nil ? palette.color("brand") : statusColor(status, moreIsFine: false, palette))
        let textColor = !d.logged || d.future ? "subtle" : (status == .below ? "ink" : "on-primary")
        return Button { Task { await days.select(d.day) } } label: {
            Text("\(n)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.color(textColor))
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(RoundedRectangle(cornerRadius: 6).fill(fill))
                .overlay {
                    if !d.logged || d.future {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(palette.color(d.future ? "line" : "muted"), style: StrokeStyle(lineWidth: 1, dash: d.future ? [] : [3, 2]))
                    }
                }
                .overlay { if isToday { RoundedRectangle(cornerRadius: 7).stroke(palette.color("action"), lineWidth: 2).padding(-1.5) } }
                .overlay { if selected { RoundedRectangle(cornerRadius: 7).stroke(palette.color("ink"), lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .disabled(d.future)
        .accessibilityLabel("\(monthName(month)) \(n): \(word(d))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - 6. Macro split

struct MacroSplitCard: View {
    let dashboard: DashboardModel
    let days: DayStore
    @Environment(\.palette) private var palette
    @Environment(\.dateLook) private var dateLook

    private var key: String { dashboard.macrosKey }

    private struct Part {
        let name: String
        let color: String
        let share: (MacroSplit.Shares) -> Int
        let grams: (MacroSplit) -> Double
    }

    private let parts = [
        Part(name: "Protein", color: "info", share: \.protein, grams: \.protein_g),
        Part(name: "Carbs", color: "warning", share: \.carbs, grams: \.carbs_g),
        Part(name: "Fat", color: "brand", share: \.fat, grams: \.fat_g),
    ]

    var body: some View {
        let model = dashboard.macros
        let data = model.value(for: key)
        Card {
            ChartHeader(title: "Macro split", trailing: "share of calories")
            PhaseBody(phase: model.phase(for: key)) {
                if let data { content(data) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showMacros() }
    }

    @ViewBuilder private func content(_ m: MacrosStats) -> some View {
        if let now = m.thisWeek.shares {
            let diff = m.lastWeek.shares.map { now.protein - $0.protein }
            Headline(
                big: "\(now.protein)%", unit: "from protein this week",
                detail: diff.map { "\($0 >= 0 ? "↑" : "↓") \(abs($0)) points on last week" }
            )
        }
        row(days.isToday ? "Today" : DayText.short(days.selected, dateLook), note: "\(groupedText(m.day.calories)) cal\(days.isToday ? " so far" : "")", m.day)
        row("This week avg", note: "\(groupedText(m.thisWeek.calories)) cal/day", m.thisWeek)
        row("Last week avg", note: "\(groupedText(m.lastWeek.calories)) cal/day", m.lastWeek)
        Note("Share = each macro's calories (protein and carbs 4 cal/g, fat 9 cal/g) out of the total")
    }

    private func row(_ name: String, note: String, _ s: MacroSplit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(palette.color("ink"))
                Spacer()
                if s.shares != nil { Text(note).font(.caption).foregroundStyle(palette.color("subtle")) }
            }
            if let shares = s.shares {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(parts, id: \.name) { p in
                            let share = p.share(shares)
                            palette.color(p.color)
                                .frame(width: max(0, (geo.size.width - 4) * CGFloat(share) / 100))
                                .overlay(alignment: .leading) {
                                    if share >= 8 {
                                        Text("\(share)%").font(.caption.weight(.bold)).foregroundStyle(palette.color("on-primary")).padding(.leading, 6)
                                    }
                                }
                        }
                    }
                }
                .frame(height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(name): " + parts.map { "\($0.name.lowercased()) \($0.share(shares)) percent" }.joined(separator: ", "))
                HStack {
                    ForEach(parts, id: \.name) { p in
                        Text("\(p.name) \(groupedText(p.grams(s))) g").font(.caption).foregroundStyle(palette.color("subtle")).monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Note("No food logged")
            }
        }
    }
}

// MARK: - 7. Steps & workouts

struct StepsWeekCard: View {
    let dashboard: DashboardModel
    @Environment(\.palette) private var palette

    private var key: String { dashboard.stepsWeekKey }

    var body: some View {
        let model = dashboard.stepsWeek
        let week = model.value(for: key)
        Card {
            ChartHeader(title: "Steps & workouts", trailing: week.map { weekRangeText(start: $0.weekStart, end: $0.weekEnd) })
            PhaseBody(phase: model.phase(for: key)) {
                if let week { content(week) }
            }
        }
        .task(id: "\(key)|\(dashboard.chartRevision)") { await dashboard.showStepsWeek() }
    }

    @ViewBuilder private func content(_ w: StepsWeek) -> some View {
        let s = w.summary
        if w.days.contains(where: { $0.steps != nil }) {
            Headline(big: groupedText(s.avgSteps ?? 0), unit: "avg steps/day", detail: stepsGoalText(w))
            WeekChart(bars: bars(w), top: top(w), goal: w.goalPerDay, identifier: "stepsChart")
            Legend(items: legend(w))
        } else {
            Note("No steps recorded this week yet")
        }
        Note("\(s.workouts) \(s.workouts == 1 ? "workout" : "workouts") · \(groupedText(s.workoutCalories)) cal earned this week")
    }

    private func legend(_ w: StepsWeek) -> [(Swatch, String)] {
        var items: [(Swatch, String)] = []
        if w.goalPerDay != nil {
            items.append((.fill(palette.color("info")), "Goal hit"))
            items.append((.fill(palette.color("info").opacity(0.45)), "Under goal"))
        }
        items.append((.dashed(palette.color("info")), "Today so far"))
        return items
    }

    private func top(_ w: StepsWeek) -> Double {
        max(1, (w.goalPerDay ?? 0) * 1.2, Double(w.days.compactMap(\.steps).max() ?? 0) * 1.18)
    }

    private func bars(_ w: StepsWeek) -> [DayBar] {
        w.days.map { d in
            let steps = d.steps.map(Double.init)
            let hit = w.goalHit(d)
            let fill = palette.color("info").opacity(hit == false ? 0.45 : 1)
            let state = hit == nil ? "" : hit == true ? ", goal hit" : ", under goal"
            let earned = d.workoutCalories > 0 ? ", \(groupedText(d.workoutCalories)) cal from workouts" : ""
            return DayBar(
                id: d.day, label: shortWeekday(d.day), extra: d.workoutCalories > 0 ? "+\(groupedText(d.workoutCalories))" : nil,
                value: steps, valueText: compactText(steps ?? 0), fill: fill,
                words: "\(shortWeekday(d.day)): \(steps.map { "\(groupedText($0)) steps\(state)" } ?? "no steps recorded")\(earned)\(d.isToday ? ", today so far" : "")",
                isToday: d.isToday
            )
        }
    }
}
