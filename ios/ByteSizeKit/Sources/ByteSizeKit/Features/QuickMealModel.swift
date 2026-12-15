import Foundation
import Observation

/// A quick meal opened from a food list (2026-12-07): its foods, to log together or to change. Every change (an amount,
/// a food added or deleted, the name) is saved to the quick meal at once; one the server refuses is put back.
@MainActor
@Observable
public final class QuickMealModel {
    /// What "Edit name and nutrition" opens: the food's editor, or the recipe's.
    public enum FoodEdit: Hashable, Sendable {
        case food(Food)
        case recipe(Int)
    }

    public static let lastFood = "A quick meal needs at least one food. To remove it all, delete the quick meal."

    public let food: Food
    public private(set) var name: String
    public var meal: Meal
    public private(set) var items: [EditItem] = []
    public private(set) var loaded = false
    public private(set) var saving = false
    public private(set) var logging = false
    public private(set) var message: String?

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private let dayStore: DayStore

    public init(api: APIClient, dayStore: DayStore, food: Food, meal: Meal) {
        self.api = api
        self.dayStore = dayStore
        self.food = food
        self.meal = meal
        name = food.name
    }

    public func load() async {
        do {
            let detail = try await api.send(MyFoodsAPI.detail(id: food.id)).food
            items = (detail.items ?? []).map(EditItem.init)
            name = detail.name ?? name
            message = nil
            loaded = true // only a loaded meal can be changed: saving an unloaded one would empty it
        } catch is CancellationError {
            return // the screen went away: the next appearance tries again
        } catch {
            message = FoodEditorModel.errorText(error)
        }
    }

    public var totalCalories: Int { Int(EditItem.sum(items)["calories"].rounded()) }
    public var canLog: Bool { loaded && !items.isEmpty && !logging && !saving }

    /// Logs every food, one entry each, to the day being looked at.
    public func logAll() async -> Bool {
        guard canLog else { return false }
        logging = true
        defer { logging = false }
        do {
            _ = try await api.send(MyFoodsAPI.logMeal(foodId: food.id, day: dayStore.selected, meal: meal, items: items.map(\.body)))
            message = nil
            dayStore.reloadSoon() // after the ✓ (2026-12-09)
            return true
        } catch {
            message = FoodEditorModel.errorText(error)
            return false
        }
    }

    // MARK: - Changes

    /// A quick meal can't hold another quick meal.
    public func allows(_ food: Food) -> Bool { !food.isQuickMeal }

    @discardableResult
    public func add(_ item: EditItem) async -> Bool { await save(name, items + [item]) }

    @discardableResult
    public func delete(_ id: EditItem.ID) async -> Bool {
        guard items.count > 1 else {
            message = Self.lastFood
            return false
        }
        return await save(name, items.filter { $0.id != id })
    }

    @discardableResult
    public func setPortion(_ id: EditItem.ID, servingIndex: Int, unit: String, quantity: Double) async -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        var changed = items
        changed[i].setPortion(servingIndex: servingIndex, unit: unit, quantity: quantity)
        return await save(name, changed)
    }

    @discardableResult
    public func rename(_ to: String) async -> Bool {
        let trimmed = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != name else { return false }
        return await save(trimmed, items)
    }

    /// Deletes the quick meal itself (what it logged stays in the log).
    public func deleteMeal() async -> Bool {
        do {
            _ = try await api.send(MyFoodsAPI.delete(id: food.id))
            return true
        } catch {
            message = FoodEditorModel.errorText(error)
            return false
        }
    }

    /// Shown at once; put back if the server says no.
    private func save(_ newName: String, _ newItems: [EditItem]) async -> Bool {
        guard loaded, !saving else { return false }
        let before = (name, items)
        (name, items) = (newName, newItems)
        saving = true
        defer { saving = false }
        do {
            _ = try await api.send(MyFoodsAPI.updateMeal(id: food.id, name: newName, items: newItems.map(\.body)))
            message = nil
            return true
        } catch {
            (name, items) = before
            message = FoodEditorModel.errorText(error)
            return false
        }
    }

    // MARK: - A food's own name and nutrition

    /// The editor for an item's food. The person's own is read whole first, so saving keeps its brand and barcode.
    public func editor(for item: EditItem) async -> FoodEdit? {
        if item.food.kind == "cache" { return .food(item.asFood) }
        if item.foodKind == "recipe" { return .recipe(item.food.id) }
        do {
            let own = try await api.send(MyFoodsAPI.food(id: item.food.id)).food
            message = nil
            return .food(own)
        } catch {
            message = FoodEditorModel.errorText(error)
            return nil
        }
    }

    /// The food was edited: the meal uses it as it is now. A database food became the person's own copy ("My edit").
    public func edited(_ id: EditItem.ID, as saved: Food?) async {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var changed = items
        if let saved { changed[i] = changed[i].using(saved) }
        if await save(name, changed) { await load() }
    }

    public func foodEditor(_ food: Food) -> FoodEditorModel { FoodEditorModel(api: api, food: food) }
    public func recipeEditor(id: Int) -> RecipeEditorModel { RecipeEditorModel(api: api, id: id) }
    public func picker(allowed: @escaping (Food) -> Bool) -> FoodPickerModel { FoodPickerModel(api: api, allowed: allowed) }
    /// A recipe's Add ingredient, opened from here (CR-3).
    public func ingredientPicker(allows: @escaping (Food) -> Bool, onAdd: @escaping ([EditItem]) -> Void) -> IngredientPicker {
        IngredientPicker(api: api, dayStore: dayStore, allows: allows, onAdd: onAdd)
    }
}
