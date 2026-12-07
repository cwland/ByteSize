import ByteSizeKit
import SwiftUI

/// A logged food (2026-12-07): its amount, meal and day, saved together; the star, the Restaurant switch, Copy and
/// Delete. Water: the amount typed in fl oz or ml.
struct EditEntrySheet: View {
    let entry: LogEntry
    let units: Units
    let log: FoodLogModel
    let favorites: FavoriteFoods
    /// The real today, for the Yesterday and Today choices.
    let today: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var meal: Meal
    @State private var day: String
    @State private var pickingDay = false
    @State private var restaurant: Bool
    @State private var marking = false
    @State private var saving = false
    @State private var copying = false
    @State private var error: String?
    @State private var amount = ""
    @State private var portion: PortionModel
    @State private var askingBig = false
    @State private var wheelOpen = false
    @State private var shownWater = ""
    /// The amount as it was logged: Save shows only once it's different
    private let logged: (UnitChoice, Int, Double)

    init(entry: LogEntry, units: Units, log: FoodLogModel, favorites: FavoriteFoods, today: String) {
        self.entry = entry
        self.units = units
        self.log = log
        self.favorites = favorites
        self.today = today
        _meal = State(initialValue: entry.meal)
        _day = State(initialValue: entry.day)
        _restaurant = State(initialValue: entry.isRestaurant)
        let p = PortionModel(entry: entry)
        _portion = State(initialValue: p)
        logged = (p.choice, p.whole, p.fraction)
    }

    private var amountChanged: Bool { (portion.choice, portion.whole, portion.fraction) != logged }
    private var changed: Bool {
        entry.isWater ? amount != shownWater : amountChanged || meal != entry.meal || day != entry.day
    }
    private var yesterday: String { DayText.day(DayText.date(today).addingTimeInterval(-86400)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(entry.icon).font(.largeTitle)
                        VStack(alignment: .leading) {
                            Text(entry.name).font(.headline)
                            if let brand = entry.brand { BrandLine(brand: brand, restaurant: restaurant, detail: "") }
                        }
                        Spacer()
                        if !entry.isWater {
                            Text(portion.previewCalories.map { "≈ \($0) cal" } ?? "—")
                                .font(.headline).monospacedDigit()
                                .foregroundStyle(palette.color("subtle"))
                                .accessibilityLabel(portion.previewCalories.map { "About \($0) calories" } ?? "Enter an amount")
                                .accessibilityIdentifier("previewCalories")
                        }
                        if let food = entry.starFood {
                            FavoriteButton(name: entry.name, isOn: favorites.isOn(food)) { error = await favorites.toggle(food) }
                        }
                    }
                }
                if let error {
                    Text(error).foregroundStyle(palette.color("error")).accessibilityIdentifier("entryError")
                }
                if entry.isWater {
                    Section("Amount (\(units.waterUnit))") {
                        TextField("Amount", text: $amount).keyboardType(.decimalPad)
                    }
                } else {
                    Section {
                        ServingRow(portion: portion, open: $wheelOpen)
                    }
                    Section("Meal") { MealPills(meal: $meal).barRow() }
                    Section("Day") {
                        dayBar.barRow()
                        if pickingDay {
                            DatePicker("Day", selection: Binding { DayText.date(day) } set: { day = DayText.day($0) }, displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                        }
                    }
                    if let brand = entry.brand {
                        Section { restaurantSwitch(brand) }
                    }
                    Section {
                        Button("Copy to another meal or day") { copying = true }
                            .accessibilityIdentifier("copyEntry")
                        Button("Delete from log", role: .destructive) {
                            Task {
                                await log.delete(entry) // Undo shows on the Food Log
                                dismiss()
                            }
                        }
                        .accessibilityIdentifier("deleteEntry")
                    }
                    NutritionSection(portion: portion)
                }
            }
            .keyboardDone() // a way to put the keyboard away (2026-12-01)
            .sheet(isPresented: $copying) { MoveCopySheet(entry: entry, copy: true, log: log, today: today) }
            .navigationTitle("Logged food")
            .navigationBarTitleDisplayMode(.inline)
            .alert(BigAmount.question(calories: portion.previewCalories ?? 0, name: entry.name), isPresented: $askingBig) {
                Button("Change", role: .cancel) {}
                Button("Log it") { save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(changed ? "Cancel" : "Close") { dismiss() } }
                if changed {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if !entry.isWater, portion.isBig { askingBig = true } else { save() }
                        }
                        .disabled(saving || (entry.isWater ? typedWater == nil : !portion.canLog))
                        .accessibilityIdentifier("saveEntry")
                    }
                }
            }
            .onAppear {
                let shown = (units.waterValue(ml: entry.quantity) * 10).rounded() / 10
                amount = shown.rounded() == shown ? String(Int(shown)) : String(shown)
                shownWater = amount
            }
        }
    }

    private var dayBar: some View {
        let other = day != today && day != yesterday
        return PillBar(label: "Day", pills: [
            PillBar.Pill(id: "dayPill-yesterday", title: "Yesterday", on: day == yesterday) { day = yesterday; pickingDay = false },
            PillBar.Pill(id: "dayPill-today", title: "Today", on: day == today) { day = today; pickingDay = false },
            PillBar.Pill(id: "dayPill-pick", title: other ? DayText.date(day).formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "UTC")!).month(.abbreviated).day()) : "Pick a date", on: other) {
                withAnimation { pickingDay.toggle() }
            },
        ])
    }

    /// On or off at once; back if the server says no.
    private func restaurantSwitch(_ brand: String) -> some View {
        Toggle(isOn: Binding { restaurant } set: { on in
            restaurant = on
            marking = true
            Task {
                let ok = await log.markRestaurant(entry, on)
                if !ok { restaurant = !on }
                error = ok ? nil : log.message
                marking = false
            }
        }) {
            VStack(alignment: .leading) {
                Text("Restaurant")
                Text("For everything from \(brand)").font(.caption).foregroundStyle(palette.color("subtle"))
            }
        }
        .tint(Color(hex: "#3b7d24"))
        .disabled(marking)
        .accessibilityIdentifier("restaurantSwitch")
    }

    private var typedWater: Double? { Double(amount.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? $0 : nil } }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            if entry.isWater {
                guard let typed = typedWater else { return }
                // water is typed in fl oz or ml; the server keeps ml
                await log.update(entry, quantity: (units.ml(fromWaterDisplay: typed) * 10).rounded() / 10, fraction: 1, servingIndex: entry.servingIndex)
            } else {
                guard await log.save(entry, portion: amountChanged ? portion : nil, day: day, meal: meal) else {
                    error = log.message
                    return
                }
            }
            dismiss()
        }
    }
}

private extension View {
    /// A pill bar as a form row: no row behind it.
    func barRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

/// Pick the day and meal to move (or copy) an entry to.
struct MoveCopySheet: View {
    let entry: LogEntry
    let copy: Bool
    let log: FoodLogModel
    let today: String
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var meal: Meal = .breakfast

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(entry.name).font(.headline) }
                Section("Meal") {
                    Picker("Meal", selection: $meal) {
                        ForEach(Meal.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("Day") {
                    DatePicker("Day", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                }
            }
            .keyboardDone() // a way to put the keyboard away (2026-12-01)
            .navigationTitle(copy ? "Copy to…" : "Move to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy ? "Copy" : "Move") {
                        let day = DayText.day(date)
                        Task {
                            if copy { await log.copy(entry, to: day, meal: meal) } else { await log.move(entry, to: day, meal: meal) }
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                date = DayText.date(entry.day)
                meal = entry.meal
            }
        }
    }
}
