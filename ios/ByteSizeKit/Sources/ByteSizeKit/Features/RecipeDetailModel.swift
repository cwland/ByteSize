import Foundation
import Observation

/// A saved recipe's ingredients on its Track screen (CR-1, 2026-12-15): name, amount and calories each, read from
/// the saved recipe (and again after it's edited).
@MainActor
@Observable
public final class RecipeDetailModel {
    public let id: Int
    /// nil until loaded.
    public private(set) var items: [EditItem]?
    /// The saved recipe itself (its servings and per-serving numbers), read with its ingredients.
    public private(set) var food: Food?
    public private(set) var message: String?

    @ObservationIgnored private let api: APIClient

    public init(api: APIClient, id: Int) {
        self.api = api
        self.id = id
    }

    public func load() async {
        do {
            async let detail = api.send(MyFoodsAPI.detail(id: id))
            async let saved = api.send(MyFoodsAPI.food(id: id))
            let (d, f) = try await (detail, saved)
            items = (d.food.items ?? []).map(EditItem.init)
            food = f.food
            message = nil
        } catch is CancellationError {
            return
        } catch {
            message = (error as? APIError)?.message ?? error.localizedDescription
        }
    }
}

extension EditItem {
    /// "100 g", "2 × 1 cup": the amount as the food log reads it.
    @MainActor
    public var amountText: String { portion().amountText }

    /// This amount's calories, rounded.
    public var calories: Int { Int(nutrients["calories"].rounded()) }
}
