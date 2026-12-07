import ByteSizeKit
import SwiftUI

// The weekly calorie widgets (2026-12-04 mockups), opt-in from Add widget › Calories. Both show the week holding the
// selected day; the server works out every figure (CaloriesWeekModel). The chart is drawn with shapes, as the web
// draws its own: last week as a dashed outline, this week coloured by range (SPEC-05), the range as a shaded band.

/// Loads the week for whichever card asks; keyed on the selected day and its total so a logged food refreshes it.
private struct WeekLoader: ViewModifier {
    let model: CaloriesWeekModel
    let days: DayStore

    private var total: Double? { days.dayIsFor == days.selected ? days.day?.totals["calories"] : nil }

    func body(content: Content) -> some View {
        content.task(id: "\(days.selected)|\(total.map { String(Int($0.rounded())) } ?? "-")") {
            await model.show(day: days.selected, dayTotal: total)
        }
    }
}

/// Header, the week's dates, and what to show while there's no week yet.
private struct WeekCard<Content: View>: View {
    let title: String
    let model: CaloriesWeekModel
    @ViewBuilder var content: (CaloriesWeek) -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).foregroundStyle(palette.color("ink"))
                Spacer()
                if let w = model.week {
                    Text(weekRangeText(w)).font(.caption).foregroundStyle(palette.color("subtle"))
                }
            }
            switch model.state {
            case .loading where model.week == nil:
                ProgressView().frame(maxWidth: .infinity)
            case .needsUpdate:
                Text("Update your ByteSize server to use this widget").font(.footnote).foregroundStyle(palette.color("subtle"))
            case .failed(let message) where model.week == nil:
                Text(message).font(.footnote).foregroundStyle(palette.color("error"))
            default:
                if let w = model.week { content(w) }
            }
        }
    }
}

/// "8,120 this week", or that nothing's logged yet.
private struct Headline: View {
    let week: CaloriesWeek
    var trailing: String?
    var trailingColor = "subtle"
    @Environment(\.palette) private var palette

    var body: some View {
        if week.summary.loggedDays > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(caloriesText(week.summary.total)).font(.title.bold()).foregroundStyle(palette.color("ink"))
                Text("this week").font(.subheadline).foregroundStyle(palette.color("subtle"))
                Spacer()
                if let trailing {
                    Text(trailing).font(.subheadline.weight(.semibold)).foregroundStyle(palette.color(trailingColor))
                }
            }
        } else {
            Text("Nothing logged this week yet").foregroundStyle(palette.color("subtle"))
        }
    }
}

struct CaloriesCompareCard: View {
    let model: CaloriesWeekModel
    let days: DayStore
    @Environment(\.palette) private var palette

    var body: some View {
        WeekCard(title: "Calories vs last week", model: model) { w in
            Headline(week: w, trailing: w.summary.avgPerLoggedDay.map { "\(caloriesText($0)) avg/day" }, trailingColor: "success")
            if hasCompareLine(w) { comparison(w) }
            WeekBarsView(week: w, mode: .compare)
            HStack(spacing: 12) {
                if w.range != nil {
                    Text("\(w.summary.daysInRange) in range · \(w.summary.daysUnder) under · \(w.summary.daysOver) over")
                }
                Spacer()
                if let avg = w.summary.lastWeekAvg {
                    Text("Last week avg \(caloriesText(avg))")
                }
            }
            .font(.caption)
            .foregroundStyle(palette.color("subtle"))
        }
        .modifier(WeekLoader(model: model, days: days))
    }

    private func comparison(_ w: CaloriesWeek) -> some View {
        let diff = w.summary.diff
        let color = diff == nil || diff == 0 ? "subtle" : diff! < 0 ? "success" : "error"
        return HStack(spacing: 6) {
            if let diff, diff != 0 {
                Image(systemName: diff < 0 ? "arrow.down" : "arrow.up")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.color(color))
                    .accessibilityHidden(true)
            }
            Text(compareText(w)).font(.subheadline.weight(diff == nil || diff == 0 ? .regular : .semibold)).foregroundStyle(palette.color(color))
        }
    }
}

struct CaloriesByMealCard: View {
    let model: CaloriesWeekModel
    let days: DayStore
    @Environment(\.palette) private var palette

    var body: some View {
        WeekCard(title: "Calories by meal", model: model) { w in
            Headline(week: w, trailing: w.range.map { "Range \(caloriesText(Int($0.min.rounded())))–\(caloriesText(Int($0.max.rounded())))" })
            WeekBarsView(week: w, mode: .meals)
            if w.summary.loggedDays > 0 { table(w) }
        }
        .modifier(WeekLoader(model: model, days: days))
    }

    private func table(_ w: CaloriesWeek) -> some View {
        let biggest = w.summary.biggestMeal
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            // (modifiers go on the cells: a modified GridRow stops being a row)
            GridRow {
                Text("Meal").font(.caption).foregroundStyle(palette.color("muted"))
                Text("Avg/day").font(.caption).foregroundStyle(palette.color("muted")).gridColumnAlignment(.trailing)
                Text("Share").font(.caption).foregroundStyle(palette.color("muted")).gridColumnAlignment(.trailing)
            }
            ForEach(w.summary.meals) { m in
                let weight: Font.Weight = m.meal == biggest ? .semibold : .regular
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: Theme.mealColors[m.meal] ?? "#888888")).frame(width: 12, height: 12)
                        Text(WeekBarsView.mealName(m.meal)).fontWeight(weight)
                    }
                    Text(caloriesText(m.avgPerLoggedDay ?? 0)).fontWeight(weight).monospacedDigit()
                    Text(m.share.map { "\($0)%" } ?? "—").fontWeight(weight).monospacedDigit()
                        .foregroundStyle(palette.color(m.meal == biggest ? "ink" : "subtle"))
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(palette.color("ink"))
    }
}

/// One slot per day: last week's outline behind (compare), this week's bar, or the day stacked by meal (meals).
/// Tap a day for its figures.
struct WeekBarsView: View {
    enum Mode { case compare, meals }
    let week: CaloriesWeek
    let mode: Mode
    @Environment(\.palette) private var palette
    @State private var picked: String?
    private let plotHeight: CGFloat = 150

    static func mealName(_ meal: String) -> String {
        ["breakfast": "Breakfast", "lunch": "Lunch", "dinner": "Dinner", "snacks": "Snacks/Other"][meal] ?? meal.capitalized
    }

    private static let shortDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private func short(_ day: String) -> String { Self.shortDays[DayMath.weekday(day)] }

    private var top: Double {
        Double(weekScaleTop(week.thisWeek.map(\.total) + (mode == .compare ? week.lastWeek.map(\.total) : []), range: week.range))
    }

    private func height(_ calories: Int) -> CGFloat { CGFloat(Double(calories) / top) * plotHeight }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            callout
            ZStack(alignment: .bottom) {
                band
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(week.thisWeek.enumerated()), id: \.element.id) { i, d in
                        slot(d, ghost: mode == .compare && i < week.lastWeek.count ? week.lastWeek[i] : nil)
                    }
                }
            }
            .frame(height: plotHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(palette.color("line")).frame(height: 1) }
            HStack(spacing: 0) {
                ForEach(week.thisWeek) { d in
                    Text(short(d.day))
                        .font(.caption2.weight(d.day == week.today ? .bold : .regular))
                        .foregroundStyle(palette.color(d.day == week.today ? "on-primary" : "subtle"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background { if d.day == week.today { Capsule().fill(palette.color("action")) } }
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder private var callout: some View {
        if let p = picked, let i = week.thisWeek.firstIndex(where: { $0.day == p }) {
            let d = week.thisWeek[i]
            let parts: [String] = [
                "\(short(d.day)) · \(d.logged ? caloriesText(d.total) : "Nothing logged")",
            ] + (mode == .compare && i < week.lastWeek.count ? ["Last week \(week.lastWeek[i].logged ? caloriesText(week.lastWeek[i].total) : "—")"] : [])
              + (mode == .meals && d.logged ? d.byMeal.ordered.map { "\(Self.mealName($0.meal)) \(caloriesText($0.calories))" } : [])
            Text(parts.joined(separator: "  ·  "))
                .font(.caption)
                .foregroundStyle(palette.color("ink"))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.color("pressed")))
                .accessibilityIdentifier("weekCallout")
        }
    }

    @ViewBuilder private var band: some View {
        if let r = week.range {
            GeometryReader { geo in
                let yMax = plotHeight - CGFloat(r.max / top) * plotHeight
                let yMin = plotHeight - CGFloat(r.min / top) * plotHeight
                Rectangle().fill(palette.color("success-subtle"))
                    .frame(width: geo.size.width, height: max(0, yMin - yMax))
                    .offset(y: yMax)
                Path { p in
                    for y in [yMax, yMin] {
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(palette.color("success").opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .accessibilityHidden(true)
        }
    }

    private func slot(_ d: CaloriesWeek.Day, ghost: CaloriesWeek.LastWeekDay?) -> some View {
        ZStack(alignment: .bottom) {
            if let ghost, ghost.logged {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(palette.color("muted"), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                    .frame(width: 28, height: height(ghost.total))
            }
            if d.logged {
                switch mode {
                case .compare:
                    RoundedRectangle(cornerRadius: 4)
                        .fill(barColor(d))
                        .frame(width: 16, height: height(d.total))
                case .meals:
                    VStack(spacing: 0) {
                        ForEach(Array(d.byMeal.ordered.reversed())) { part in
                            Rectangle().fill(Color(hex: Theme.mealColors[part.meal] ?? "#888888")).frame(height: height(part.calories))
                        }
                    }
                    .frame(width: 26)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture { picked = picked == d.day ? nil : d.day }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(short(d.day)): \(d.logged ? "\(caloriesText(d.total)) calories" : "nothing logged")")
        .accessibilityAddTraits(.isButton)
    }

    /// SPEC-05: light green under the range, green in it, red over; no range: the brand colour.
    private func barColor(_ d: CaloriesWeek.Day) -> Color {
        guard week.range != nil, let status = d.status else { return palette.color("brand") }
        switch status {
        case .below: return palette.color("success").opacity(0.45)
        case .within: return palette.color("success")
        case .above: return palette.color("error")
        }
    }
}
