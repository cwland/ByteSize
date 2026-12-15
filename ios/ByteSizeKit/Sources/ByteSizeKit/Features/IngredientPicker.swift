import Foundation
import Observation

/// Add ingredient (CR-3, 2026-12-15): Track Food's screen, but what's picked goes into the recipe (or quick meal)
/// being edited instead of the day. It has its own search, lists, Scan and Photo/Describe, so the logging ones are
/// left alone. Nothing here logs: a food goes in at the amount chosen; a quick meal puts in its foods; the AI's
/// foods (Describe, a plate photo) are saved as the person's own foods first, since an ingredient must be a food.
@MainActor
@Observable
public final class IngredientPicker {
    public let track: TrackFoodModel
    public let scan: ScanModel
    public let estimate: EstimateModel
    public private(set) var busy = false
    public private(set) var message: String?

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private let allows: (Food) -> Bool
    @ObservationIgnored private let onAdd: ([EditItem]) -> Void

    /// `allows`: the editor's rule (no quick meals, not the recipe itself). `onAdd`: the items to put in.
    public init(api: APIClient, dayStore: DayStore, allows: @escaping (Food) -> Bool, onAdd: @escaping ([EditItem]) -> Void) {
        self.api = api
        self.allows = allows
        self.onAdd = onAdd
        track = TrackFoodModel(api: api, dayStore: dayStore)
        scan = ScanModel(api: api)
        estimate = EstimateModel(api: api, dayStore: dayStore)
    }

    /// Can be picked: a database food or one of the person's own the editor allows, or a quick meal (its foods go in).
    public func canUse(_ food: Food) -> Bool {
        guard food.kind == "cache" || food.kind == "user_food" else { return false }
        return food.isQuickMeal || allows(food)
    }

    /// A food at the amount chosen on Choose an amount.
    public func add(_ item: EditItem) { onAdd([item]) }

    /// A quick meal: its foods, at the amounts saved in it (a food that's gone is left out).
    @discardableResult
    public func addMeal(_ food: Food) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let detail = try await api.send(MyFoodsAPI.detail(id: food.id)).food
            let items = (detail.items ?? []).map(EditItem.init).filter { $0.available && $0.foodKind != "quick_meal" }
            guard !items.isEmpty else {
                message = "\(food.name) has no foods that can go in"
                return false
            }
            message = nil
            onAdd(items)
            return true
        } catch {
            message = (error as? APIError)?.message ?? error.localizedDescription
            return false
        }
    }

    /// The checked foods of the AI's list, each saved as the person's own food (its numbers marked AI), then put in at
    /// the amount set in the list. A failure keeps what was already saved and says why.
    @discardableResult
    public func addEstimates() async -> Bool {
        let checked = estimate.items.indices.filter { estimate.selected.indices.contains($0) && estimate.selected[$0] }.map { estimate.items[$0] }
        guard !checked.isEmpty else { return false }
        busy = true
        defer { busy = false }
        var added: [EditItem] = []
        for item in checked {
            do {
                let food = try await api.send(FoodAPI.saveFood(item.food, barcode: nil, original: item.food)).food
                added.append(EditItem(food: food, servingIndex: item.servingIndex, quantity: item.quantity))
            } catch {
                message = (error as? APIError)?.message ?? error.localizedDescription
                if !added.isEmpty { onAdd(added) }
                return false
            }
        }
        message = nil
        estimate.clearItems()
        estimate.text = ""
        onAdd(added)
        return true
    }
}
