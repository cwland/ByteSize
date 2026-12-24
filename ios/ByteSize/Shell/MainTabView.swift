import Combine
import ByteSizeKit
import SwiftUI

/// The signed-in app: the selected tab's screen, the bottom bar with the raised (+), and the radial menu over both.
struct MainTabView: View {
    @Bindable var shell: ShellModel
    let profile: ProfileModel
    let today: TodayModels
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var keyboardUp = false

    var body: some View {
        ZStack(alignment: .bottom) {
            NavigationStack {
                tabContent
                    // Room for the tab bar as a real inset (inside the stack, so each screen's lists and toasts see it)
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: TabBar.height) }
                    .navigationTitle(shell.tab.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { shell.profileOpen = true } label: {
                                Image(systemName: "person.crop.circle").font(.title3)
                            }
                            .accessibilityLabel("Profile")
                        }
                    }
            }
            // screens pushed in a tab (My Foods' amount screen) keep clear of the bar, which is under the keyboard while typing
            .environment(\.tabBarClearance, keyboardUp ? 0 : TabBar.height)

            RadialMenu(shell: shell)
            // Under the keyboard while typing (riding on top of it, it covered the next box down), and hidden: the
            // keyboard is see-through
            TabBar(shell: shell)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .opacity(keyboardUp ? 0 : 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .background(palette.color("page").ignoresSafeArea())
        .sheet(item: $shell.activeAction) { action in
            QuickActionSheet(action: action, meal: shell.activeMeal, today: today) { shell.activeAction = nil }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $shell.profileOpen) {
            ProfileSheet(profile: profile, settings: today.accountSettings, changes: today.recentChanges, health: today.health) { await today.dashboard.reloadWeight() }
        }
        // Dates on every tab and sheet in the account's format (it follows Profile › Settings at once)
        .environment(\.dateLook, DateLook(format: today.days.dateFormat, today: today.days.today))
        .environment(\.amountEntry, profile.amountEntry) // Wheels or Type it, on every amount (Profile)
        .environment(\.foodLists, profile.foodLists) // Scan Food and Describe Food (Profile)
        .environment(\.trackTools, TrackTools(units: today.units, sources: today.sources)) // Add ingredient's Track Food (CR-3)
        .task(id: ObjectIdentifier(today)) { // again when the account changes (units saved in Profile)
            await today.load()
            await today.syncHealth()
        }
        // Back in the app (maybe the next morning): follow today if that's what was showing, and read Health
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await today.days.dayMayHaveChanged()
                    await today.accountSettings.refresh() // meal times, dates and units changed on the web
                    await today.syncHealth()
                }
            }
        }
        // …and at midnight while the app stays open
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            Task { await today.days.dayMayHaveChanged() }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch shell.tab {
        case .dashboard: DashboardView(dashboard: today.dashboard, days: today.days, units: today.units)
        case .foodLog: FoodLogView(log: today.log, days: today.days, units: today.units, favorites: today.myFoods.favoriteFoods) { shell.open(.track, meal: $0) }
        case .goals: GoalsView(model: today.goals)
        case .myFoods: MyFoodsView(model: today.myFoods)
        }
    }
}

/// One (+) action, with its own models for as long as the sheet is up.
private struct QuickActionSheet: View {
    let action: QuickAction
    let close: () -> Void
    @State private var track: TrackFoodModel
    @State private var scan: ScanModel
    @State private var estimate: EstimateModel

    let units: Units
    let sources: SourceFilter

    init(action: QuickAction, meal: Meal?, today: TodayModels, close: @escaping () -> Void) {
        self.action = action
        self.close = close
        units = today.units
        sources = today.sources
        _track = State(initialValue: TrackFoodModel(api: today.api, dayStore: today.days, meal: meal))
        _scan = State(initialValue: ScanModel(api: today.api))
        _estimate = State(initialValue: EstimateModel(api: today.api, dayStore: today.days))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(action.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
                }
        }
        // Scan, Photo and Describe show the food lists and stars too (Track Food loads its own)
        .task { if action != .track { await track.load() } }
        .onChange(of: track.meal) { if action != .track { Task { await track.load() } } }
    }

    @ViewBuilder
    private var content: some View {
        switch action {
        case .track: TrackFoodSheet(model: track, sources: sources, scan: scan, estimate: estimate, units: units, close: close)
        case .scan: ScanSheet(model: scan, track: track, units: units, close: close)
        case .photo: PhotoSheet(model: estimate, track: track) { _ in close() }
        case .describe: DescribeSheet(model: estimate, track: track, units: units) { _ in close() }
        }
    }
}
