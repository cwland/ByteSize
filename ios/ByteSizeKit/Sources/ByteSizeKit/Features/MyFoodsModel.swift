import Foundation
import Observation

/// The My Foods tab: the person's custom foods, corrections, recipes and quick meals, searched, filtered and sorted
/// by the server; a food is logged to the day being looked at.
@MainActor
@Observable
public final class MyFoodsModel {
    public enum Filter: CaseIterable, Sendable {
        case all, favorites, foods, edits, recipes, meals

        public var title: String {
            switch self {
            case .all: "All"
            case .favorites: "Favorites"
            case .foods: "Foods"
            case .edits: "My edits"
            case .recipes: "Recipes"
            case .meals: "Quick meals"
            }
        }

        /// The server has no "corrections" kind: My edits asks for foods and keeps your corrections (overrides) and
        /// the foods you created (custom), CR-4 R4.2. Foods keeps the foods you created only.
        var serverKind: String {
            switch self {
            case .all, .favorites: "all"
            case .foods, .edits: "foods"
            case .recipes: "recipes"
            case .meals: "meals"
            }
        }

        func keeps(_ food: Food) -> Bool {
            switch self {
            case .foods: food.foodKind != "override"
            case .edits: food.foodKind == "override" || food.foodKind == "custom"
            default: true
            }
        }
    }

    public enum Sort: String, CaseIterable, Sendable {
        case recent, used, az

        public var title: String {
            switch self {
            case .recent: "Recent"
            case .used: "Most used"
            case .az: "A–Z"
            }
        }
    }

    public static let noFoods = "Foods you create, correct or save as recipes on the web show up here"
    public static let noMatches = "No matches"

    public var query = ""
    public var filter: Filter = .all
    public var sort: Sort = .recent
    public private(set) var foods: [Food] = []
    public private(set) var loaded = false
    /// The stars, and the Favorites filter (every starred food, database foods too).
    public let favoriteFoods: FavoriteFoods
    public private(set) var message: String?
    /// "Removed", "Hidden (it's in use)" or "Saved": the last change made here.
    public private(set) var notice: String?
    /// The meal new portions start in: the time of day's meal, worked out when it's used (the model lives all session).
    public var meal: Meal { Meal.suggested(at: now(), in: dayStore.zone, windows: dayStore.mealWindows) }

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private let dayStore: DayStore
    @ObservationIgnored private var loadNumber = 0
    @ObservationIgnored private let now: () -> Date

    public init(api: APIClient, dayStore: DayStore, now: @escaping () -> Date = Date.init) {
        self.api = api
        self.dayStore = dayStore
        favoriteFoods = FavoriteFoods(api: api)
        self.now = now
    }

    /// What to say when the list is empty (nil when it isn't).
    public var emptyText: String? {
        guard loaded, foods.isEmpty else { return nil }
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return Self.noMatches }
        return filter == .all ? Self.noFoods : filter == .favorites ? FavoriteFoods.none : Self.noMatches
    }

    public func load() async {
        loadNumber += 1
        let mine = loadNumber
        let filter = filter
        do {
            if filter == .favorites {
                let list = try await api.send(FoodAPI.favorites())
                guard mine == loadNumber else { return }
                favoriteFoods.show(list.foods)
                showFavorites()
                message = nil
                loaded = true
                return
            }
            async let starred = try? api.send(FoodAPI.favorites())
            let list = try await api.send(MyFoodsAPI.list(q: query.trimmingCharacters(in: .whitespaces), kind: filter.serverKind, sort: sort.rawValue))
            let stars = await starred
            guard mine == loadNumber else { return } // a newer search took over
            if let stars { favoriteFoods.show(stars.foods) }
            foods = list.foods.filter(filter.keeps)
            message = nil
        } catch {
            guard mine == loadNumber else { return }
            message = (error as? APIError)?.message ?? error.localizedDescription
        }
        loaded = true
    }

    /// The Favorites filter: the starred foods the search matches, A–Z.
    private func showFavorites() {
        let q = query.trimmingCharacters(in: .whitespaces)
        foods = favoriteFoods.foods.filter { q.isEmpty || "\($0.name) \($0.brand ?? "")".localizedCaseInsensitiveContains(q) }
    }

    /// The star on a row; in the Favorites filter, one taken off leaves the list.
    public func toggleFavorite(_ food: Food) async {
        message = await favoriteFoods.toggle(food)
        if filter == .favorites { showFavorites() }
    }

    /// Typing in search: wait a moment, then search unless more was typed.
    public func queryChanged() async {
        loadNumber += 1
        let mine = loadNumber
        try? await Task.sleep(for: .milliseconds(300))
        guard mine == loadNumber else { return }
        await load()
    }

    /// A quick meal's items, ready to log to the day being looked at.
    public func quickMeal(_ food: Food) -> QuickMealModel { QuickMealModel(api: api, dayStore: dayStore, food: food, meal: meal) }

    /// The + on a row (2026-12-01): its starting amount (last logged, else a serving) to the meal of the moment; a quick
    /// meal, all of its foods.
    public func quickLog(_ food: Food) async -> Bool {
        let last = food.startingAmount
        do {
            if food.isQuickMeal {
                _ = try await api.send(MyFoodsAPI.logMeal(foodId: food.id, day: dayStore.selected, meal: meal))
            } else {
                _ = try await api.send(FoodAPI.log(food: food, day: dayStore.selected, meal: meal, servingIndex: last.servingIndex, unit: AmountUnit(rawValue: last.unit) ?? .serving, quantity: last.quantity * last.fraction))
            }
            message = nil
            dayStore.reloadSoon() // after the ✓ (2026-12-09)
            return true
        } catch {
            message = (error as? APIError)?.message ?? error.localizedDescription
            return false
        }
    }

    public func log(_ food: Food, portion: PortionModel) async -> Bool {
        do {
            _ = try await api.send(FoodAPI.log(food: food, day: dayStore.selected, meal: portion.meal, servingIndex: portion.servingIndex, unit: portion.unit, quantity: portion.quantity))
            message = nil
            dayStore.reloadSoon() // after the ✓ (2026-12-09)
            return true
        } catch {
            message = (error as? APIError)?.message ?? error.localizedDescription
            return false
        }
    }

    /// The website's rule: the server deletes a food never logged or used, and hides one that is.
    public func delete(_ food: Food) async {
        do {
            let out = try await api.send(MyFoodsAPI.delete(id: food.id))
            message = nil
            notice = out.archived ? "Hidden (it's in use)" : "Removed"
            await load()
        } catch {
            notice = nil
            message = (error as? APIError)?.message ?? error.localizedDescription
        }
    }

    /// Back from an editor after Save.
    public func saved() async {
        notice = "Saved"
        await load()
    }

    public func clearNotice() { notice = nil }

    // R2: the editors, with this model's server
    public func foodEditor(_ food: Food?) -> FoodEditorModel { FoodEditorModel(api: api, food: food) }
    public func recipeEditor(id: Int?) -> RecipeEditorModel { RecipeEditorModel(api: api, id: id) }
    public func mealEditor(id: Int?) -> QuickMealEditorModel { QuickMealEditorModel(api: api, id: id) }
    public func picker(allowed: @escaping (Food) -> Bool) -> FoodPickerModel { FoodPickerModel(api: api, allowed: allowed) }
    /// A saved recipe's ingredients on its Track screen (CR-1).
    public func recipeDetail(id: Int) -> RecipeDetailModel { RecipeDetailModel(api: api, id: id) }

    /// Add ingredient / Add food in the recipe and quick meal editors (CR-3): Track Food's tools, putting into the editor.
    public func ingredientPicker(allows: @escaping (Food) -> Bool, onAdd: @escaping ([EditItem]) -> Void) -> IngredientPicker {
        IngredientPicker(api: api, dayStore: dayStore, allows: allows, onAdd: onAdd)
    }
}
