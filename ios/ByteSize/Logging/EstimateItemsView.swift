import ByteSizeKit
import SwiftUI

/// The foods the AI listed (Describe, plate photos): each checked to start; uncheck what you don't want, tap a food
/// for its amount, then Log selected (the meal is the bar at the top). Several described foods with a name together (2026-11-22 design)
/// get a One meal / Separate items switch, opening on One meal: one entry under the (renameable) name, optionally
/// saved to My foods. A food can be swiped away (or removed on its amount screen) and, in Describe, more added.
struct EstimateItemsView: View {
    @Bindable var model: EstimateModel
    /// The food whose amount screen is open: pushed by the screen holding this list (a sheet here closed itself).
    @Binding var editing: EstimatePick?
    /// Describe: an "Add a food" row asks the AI for more foods.
    var allowAdd = false
    /// After logging: how many foods were logged ("2 foods"), the one food's name, or the meal's.
    let onLogged: (String) -> Void
    @Environment(\.palette) private var palette
    /// Add ingredient (CR-3): the checked foods are saved as yours and go into the recipe at these amounts.
    @Environment(\.ingredientPicker) private var picking

    private var isMeal: Bool { picking == nil && model.showsSwitch && model.mode == .meal }

    var body: some View {
        if model.showsSwitch && picking == nil {
            Section {
                Picker("Log as", selection: $model.mode) {
                    Text("One meal").tag(EstimateModel.LogMode.meal)
                    Text("Separate items").tag(EstimateModel.LogMode.items)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("logAs")
                if isMeal {
                    TextField("Meal name", text: $model.mealName)
                        .accessibilityLabel("Meal name")
                        .accessibilityIdentifier("mealName")
                }
            }
        }
        Section(isMeal ? "Made with" : "What the AI found") {
            ForEach(Array(model.items.enumerated()), id: \.offset) { i, item in
                let on = isMeal || (model.selected.indices.contains(i) && model.selected[i])
                HStack(spacing: 12) {
                    if !isMeal {
                        Button { model.toggle(at: i) } label: {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .foregroundStyle(on ? palette.color("primary") : palette.color("subtle"))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Include \(item.food.name)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("check-\(item.food.name)")
                    }
                    // The rest of the row: the amount wheel, in this food's own servings (L1)
                    Button { editing = EstimatePick(id: i) } label: {
                        HStack(spacing: 12) {
                            Text(item.food.icon).font(.title2).opacity(on ? 1 : 0.5)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.food.name).foregroundStyle(palette.color(on ? "ink" : "subtle"))
                                    AIChip()
                                }
                                Text("\(LabelReview.number(item.quantity)) × \(item.food.servings.indices.contains(item.servingIndex) ? item.food.servings[item.servingIndex].label : "serving") · ≈ \(Int(item.calories.rounded())) cal")
                                    .font(.caption)
                                    .foregroundStyle(palette.color("subtle"))
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(palette.color("subtle"))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("item-\(item.food.name)")
                }
                .swipeActions {
                    Button(role: .destructive) { model.remove(at: i) } label: { Label("Remove", systemImage: "trash") }
                }
            }
            if allowAdd {
                HStack {
                    TextField("Add a food, e.g. a black coffee", text: $model.addText)
                        .accessibilityLabel("Add a food")
                        .accessibilityIdentifier("addFoodField")
                        .id(model.addBox)
                        .disabled(model.adding)
                    if model.adding {
                        ProgressView()
                    } else {
                        // The keyboard closes first (2026-12-08): still up, it could put the words back after they're cleared
                        Button("Add") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            Task { await model.addFood() }
                        }
                            .buttonStyle(.borderless)
                            .disabled(model.addText.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                            .accessibilityIdentifier("addFood")
                    }
                }
            }
        }
        Section {
            if isMeal {
                Toggle("Save to My foods", isOn: $model.saveToMyFoods)
                    .accessibilityIdentifier("saveToMyFoods")
            }
            HStack {
                Text("Total")
                Spacer()
                Text("≈ \(model.totalCalories) cal").monospacedDigit()
            }
            if let picking {
                Button {
                    Haptics.pressed()
                    Task { await picking.addEstimates() }
                } label: {
                    let n = model.selected.filter { $0 }.count
                    AddButtonLabel(title: n == 1 ? "Add 1 food" : "Add \(n) foods", busy: picking.busy)
                }
                .disabled(model.selected.filter { $0 }.isEmpty || picking.busy)
                .accessibilityIdentifier("addEstimates")
            } else {
                Button {
                    Haptics.pressed()
                    Task {
                        let meal = isMeal ? model.mealName.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                        let names = model.items.indices.filter { model.selected[$0] }.map { model.items[$0].food.name }
                        let addedTo = model.meal
                        if await model.logSelected() {
                            Haptics.added(meal: addedTo, count: isMeal ? 1 : names.count)
                            onLogged(meal ?? (names.count == 1 ? names[0] : "\(names.count) foods"))
                        }
                    }
                } label: {
                    AddButtonLabel(title: AddedNotice.buttonTitle(meal: model.meal, count: isMeal ? 1 : model.selected.filter { $0 }.count), busy: model.busy)
                }
                .disabled(!model.canLog)
                .accessibilityIdentifier("logSelected")
            }
        }
    }
}

/// Which found food's amount screen is open.
struct EstimatePick: Identifiable, Hashable { let id: Int }

extension View {
    /// The amount screen for a found food, pushed onto the screen holding the list.
    func estimateAmount(_ editing: Binding<EstimatePick?>, model: EstimateModel) -> some View {
        navigationDestination(item: editing) { pick in
            if model.items.indices.contains(pick.id) {
                ItemAmountScreen(item: model.items[pick.id], onRemove: { model.remove(at: pick.id) }) { servingIndex, quantity in
                    model.setPortion(servingIndex: servingIndex, quantity: quantity, at: pick.id)
                }
            }
        }
    }
}

/// One AI-listed food's amount on the wheel (its own servings only: estimates are logged in their servings).
/// Pushed: Back leaves it unchanged, Done keeps the new amount.
private struct ItemAmountScreen: View {
    @State private var portion: PortionModel
    let onRemove: () -> Void
    let onDone: (Int, Double) -> Void
    @Environment(\.dismiss) private var dismiss

    init(item: EstimateItem, onRemove: @escaping () -> Void, onDone: @escaping (Int, Double) -> Void) {
        self.onRemove = onRemove
        let p = PortionModel(name: item.food.name, icon: item.food.icon, servings: item.food.servings, nutrients: item.food.nutrients, meal: .snacks, servingsOnly: true)
        p.choice = .serving(item.servingIndex)
        (p.whole, p.fraction) = PortionModel.split(item.quantity)
        _portion = State(initialValue: p)
        self.onDone = onDone
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(portion.icon).font(.largeTitle)
                    Text(portion.name).font(.headline)
                    Spacer()
                    Text(portion.previewCalories.map { "≈ \($0) cal" } ?? "—").monospacedDigit()
                }
            }
            Section("Amount") { AmountInput(portion: portion) }
            Section {
                Button("Remove from the list", role: .destructive) {
                    onRemove()
                    dismiss()
                }
                .accessibilityIdentifier("removeItem")
            }
        }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    onDone(portion.servingIndex, portion.quantity)
                    dismiss()
                }
                .disabled(!portion.canLog)
                .accessibilityIdentifier("amountDone")
            }
        }
    }
}
