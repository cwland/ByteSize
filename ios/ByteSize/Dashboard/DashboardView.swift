import ByteSizeKit
import SwiftUI

extension DashboardWidget {
    var title: String {
        switch self {
        case .calendar: "Calendar"
        case .overview: "Today's overview"
        case .water: "Water"
        case .weight: "Weight"
        case .streak: "Streak"
        case .badges: "Badges"
        case .shots: "Shot tracking"
        case .caloriesWeekCompare: "Calories vs last week"
        case .caloriesWeekByMeal: "Calories by meal"
        case .nutrientWeek: "Nutrients this week"
        case .weightTrend: "Weight trend"
        case .eatingVsScale: "Eating vs the scale"
        case .shotCycle: "Your shot cycle"
        case .caloriesMonth: "Month calendar"
        case .macroSplit: "Macro split"
        case .stepsWeek: "Steps & workouts"
        }
    }

    var systemImage: String {
        switch self {
        case .calendar: "calendar"
        case .overview: "chart.bar"
        case .water: "drop"
        case .weight: "scalemass"
        case .streak: "flame"
        case .badges: "rosette"
        case .shots: "syringe"
        case .caloriesWeekCompare: "chart.bar.xaxis"
        case .caloriesWeekByMeal: "chart.bar.doc.horizontal"
        case .nutrientWeek: "chart.bar"
        case .weightTrend: "chart.line.uptrend.xyaxis"
        case .eatingVsScale: "scalemass"
        case .shotCycle: "syringe"
        case .caloriesMonth: "calendar"
        case .macroSplit: "chart.pie"
        case .stepsWeek: "figure.walk"
        }
    }
}

/// The Dashboard: the person's widgets in their order. Edit (or long-press a card) to reorder, remove or add.
struct DashboardView: View {
    @Bindable var dashboard: DashboardModel
    let days: DayStore
    let units: Units
    @Environment(\.palette) private var palette
    @State private var drawerOpen = false

    var body: some View {
        Group {
            if dashboard.editing {
                editList
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        if let error = days.error {
                            MessageBanner(text: error) {}
                        }
                        ForEach(dashboard.widgets) { widget in
                            card(widget)
                                .contextMenu {
                                    Button("Edit Dashboard", systemImage: "square.and.pencil") { dashboard.startEditing() }
                                }
                        }
                    }
                    .padding()
                    .animation(.easeInOut(duration: 0.2), value: days.dayIsFor) // SPEC-04
                }
                .refreshable {
                    await days.reload()
                    await dashboard.load()
                }
            }
        }
        .background(palette.color("page").ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if dashboard.editing {
                    Button("Cancel") { dashboard.cancelEditing() }
                } else {
                    Button("Edit") { dashboard.startEditing() }
                }
            }
            if dashboard.editing {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { Task { await dashboard.finishEditing() } }
                }
            }
        }
        .sheet(isPresented: $drawerOpen) {
            WidgetDrawer(dashboard: dashboard)
        }
        .safeAreaInset(edge: .bottom) {
            if let message = dashboard.message {
                MessageBanner(text: message) { dashboard.clearMessage() }
                    .padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder
    private func card(_ widget: DashboardWidget) -> some View {
        switch widget {
        case .calendar: Card { DayStrip(days: days) }
        case .overview: OverviewCard(days: days, units: units)
        case .water: WaterCard(dashboard: dashboard, days: days, units: units)
        case .weight: WeightCard(dashboard: dashboard, days: days, units: units)
        case .streak: StreakCard(days: days)
        case .badges: BadgesCard(dashboard: dashboard, units: units)
        case .shots: ShotCard(dashboard: dashboard, days: days)
        case .caloriesWeekCompare: CaloriesCompareCard(model: dashboard.caloriesWeek, days: days)
        case .caloriesWeekByMeal: CaloriesByMealCard(model: dashboard.caloriesWeek, days: days)
        case .nutrientWeek: NutrientWeekCard(dashboard: dashboard)
        case .weightTrend: WeightTrendCard(dashboard: dashboard, days: days, units: units)
        case .eatingVsScale: EatingVsScaleCard(dashboard: dashboard, units: units)
        case .shotCycle:
            // only while GLP-1 tracking is on (Add widget says so)
            if dashboard.glp1On { ShotCycleCard(dashboard: dashboard, days: days) }
        case .caloriesMonth: CaloriesMonthCard(dashboard: dashboard, days: days)
        case .macroSplit: MacroSplitCard(dashboard: dashboard, days: days)
        case .stepsWeek: StepsWeekCard(dashboard: dashboard)
        }
    }

    private var editList: some View {
        List {
            Section {
                ForEach(dashboard.widgets) { widget in
                    Label(widget.title, systemImage: widget.systemImage)
                        .accessibilityIdentifier("edit-\(widget.rawValue)")
                }
                .onMove { dashboard.move(from: $0, to: $1) }
                .onDelete { offsets in
                    for i in offsets.map({ dashboard.widgets[$0] }) { dashboard.remove(i) }
                }
            } footer: {
                Text("Drag ≡ to reorder. Tap ⊖ to remove.")
            }
            if !dashboard.hidden.isEmpty {
                Section {
                    Button("Add widget", systemImage: "plus.circle") { drawerOpen = true }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
    }
}

/// Widgets not on the Dashboard, to add back.
struct WidgetDrawer: View {
    let dashboard: DashboardModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var detent: PresentationDetent

    init(dashboard: DashboardModel) {
        self.dashboard = dashboard
        // a long list opens tall enough to see most of it
        _detent = State(initialValue: dashboard.hidden.count > 5 ? .large : .medium)
    }

    var body: some View {
        NavigationStack {
            List {
                // Widgets with no section first, then each section under its heading (2026-12-04: "Calories")
                let plain = dashboard.hidden.filter { $0.section == nil }
                if !plain.isEmpty {
                    Section { ForEach(plain) { row($0) } }
                }
                ForEach(sections, id: \.self) { name in
                    Section {
                        ForEach(dashboard.hidden.filter { $0.section == name }) { row($0) }
                    } header: {
                        Text(name).accessibilityIdentifier("drawerHeading-\(name)")
                    }
                }
            }
            .navigationTitle("Add widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private var sections: [String] {
        dashboard.hidden.compactMap(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Shot cycle needs GLP-1 tracking; its row stays, with the reason, until it's on
    private func note(_ widget: DashboardWidget) -> String? {
        widget == .shotCycle && !dashboard.glp1On ? "Turn on GLP-1 tracking to use this" : nil
    }

    private func row(_ widget: DashboardWidget) -> some View {
        let note = note(widget)
        return Button {
            dashboard.add(widget)
            // nothing left to add (a row waiting on a setting stays, so the drawer stays too)
            if dashboard.hidden.allSatisfy({ self.note($0) != nil }) { dismiss() }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(widget.title, systemImage: widget.systemImage)
                if let note { Text(note).font(.caption).foregroundStyle(palette.color("subtle")) }
            }
        }
        .disabled(note != nil)
    }
}
