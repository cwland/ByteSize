import ByteSizeKit
import SwiftUI

/// A quick meal (2026-12-07): add it all to the chosen meal, or change it. Tap a food to edit or delete it, swipe to
/// delete, Add food for another. Changes are saved to the quick meal as they're made.
struct QuickMealView: View {
    @State var model: QuickMealModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var route: Route?
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false

    private enum Route: Hashable {
        case item(EditItem.ID)
        case pick
    }

    var body: some View {
        List {
            if let message = model.message {
                Section { Text(message).foregroundStyle(palette.color("error")).accessibilityIdentifier("mealMessage") }
            }
            if model.loaded {
                ItemsSection(title: "Foods", addTitle: "Add food", removeTitle: "Delete", items: model.items,
                             onAmount: { route = .item(model.items[$0].id) },
                             onRemove: { i in
                                 let id = model.items[i].id
                                 Task { await model.delete(id) }
                             },
                             onAdd: { route = .pick })
                    .disabled(model.saving)
                Section {
                    HStack {
                        Text("Total")
                        Spacer()
                        Text("\(model.totalCalories) cal").monospacedDigit().contentTransition(.numericText())
                    }
                    Button {
                        Task {
                            let meal = model.meal, count = model.items.count
                            if await model.logAll() { Haptics.added(meal: meal, count: count); dismiss() }
                        }
                    } label: {
                        HStack { Spacer(); Text(AddedNotice.buttonTitle(meal: model.meal, count: model.items.count)).bold(); Spacer() }
                    }
                    .disabled(!model.canLog)
                    .accessibilityIdentifier("logMeal")
                }
                Section {
                    Button("Delete quick meal", role: .destructive) { deleting = true }
                        .accessibilityIdentifier("deleteMeal")
                }
            } else if model.message == nil {
                Section { ProgressView() }
            } else {
                Section { Button("Try again") { Task { await model.load() } } }
            }
        }
        .mealBar($model.meal)
        .navigationTitle(model.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Rename") {
                    newName = model.name
                    renaming = true
                }
                .disabled(!model.loaded || model.saving)
                .accessibilityIdentifier("renameMeal")
            }
        }
        .alert("Rename quick meal", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { Task { await model.rename(newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(model.name)?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { if await model.deleteMeal() { dismiss() } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What you've already logged stays in your log.")
        }
        .task { if !model.loaded { await model.load() } }
        .navigationDestination(item: $route) { r in
            switch r {
            case .pick:
                ItemPickerView(title: "Add food", model: model.picker(allowed: model.allows)) { item in
                    route = nil
                    Task { await model.add(item) }
                }
            case .item(let id):
                if let item = model.items.first(where: { $0.id == id }) {
                    QuickItemView(item: item, model: model) { route = nil }
                }
            }
        }
    }
}

/// One food of a quick meal: its amount in the meal, its own name and nutrition, or delete it from the meal.
private struct QuickItemView: View {
    let item: EditItem
    let model: QuickMealModel
    /// Back to the quick meal.
    let done: () -> Void
    @State private var portion: PortionModel
    @State private var editing: QuickMealModel.FoodEdit?
    @State private var opening = false
    private let start: (UnitChoice, Int, Double)
    @Environment(\.palette) private var palette

    init(item: EditItem, model: QuickMealModel, done: @escaping () -> Void) {
        self.item = item
        self.model = model
        self.done = done
        let p = item.portion()
        _portion = State(initialValue: p)
        start = (p.choice, p.whole, p.fraction)
    }

    private var changed: Bool { (portion.choice, portion.whole, portion.fraction) != start }

    var body: some View {
        Form {
            if let message = model.message {
                Text(message).foregroundStyle(palette.color("error"))
            }
            Section {
                HStack {
                    Text(item.icon).font(.largeTitle)
                    Text(item.name).font(.headline)
                    Spacer()
                    Text(portion.previewCalories.map { "\($0) cal" } ?? "—").monospacedDigit()
                }
            }
            Section("Amount in this meal") { AmountInput(portion: portion) }
            Section {
                if item.available {
                    Button {
                        opening = true
                        Task {
                            editing = await model.editor(for: item)
                            opening = false
                        }
                    } label: {
                        HStack {
                            Text(item.foodKind == "recipe" ? "Edit recipe" : "Edit name and nutrition").foregroundStyle(palette.color("ink"))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(palette.color("subtle"))
                        }
                    }
                    .disabled(opening)
                    .accessibilityIdentifier("editItemFood")
                }
                Button("Delete from \(model.name)", role: .destructive) {
                    Task { if await model.delete(item.id) { done() } }
                }
                .accessibilityIdentifier("deleteItem")
            }
        }
        .keyboardDone() // a way to put the keyboard away (2026-12-01)
        .disabled(model.saving)
        .navigationTitle("Edit food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        if await model.setPortion(item.id, servingIndex: portion.servingIndex, unit: portion.unit.rawValue, quantity: portion.quantity) { done() }
                    }
                }
                .disabled(!changed || !portion.canLog || model.saving) // untouched: kept exactly as saved
                .accessibilityIdentifier("saveItem")
            }
        }
        .navigationDestination(item: $editing) { edit in
            switch edit {
            case .food(let food):
                FoodEditorView(model: model.foodEditor(food), onSaved: {}, onSavedFood: { saved in finish(saved) })
            case .recipe(let id):
                RecipeEditorView(model: model.recipeEditor(id: id), picker: model.picker) { finish(nil) }
            }
        }
    }

    /// Saved: the meal picks the food up as it is now, and this screen goes back to it.
    private func finish(_ saved: Food?) {
        let id = item.id
        Task {
            try? await Task.sleep(for: .milliseconds(600)) // the editor slides away first
            done()
            await model.edited(id, as: saved)
        }
    }
}
