import Foundation
import Observation

/// What Track Food shows before a search (2026-12-07): the same tabs as the web app's Add food.
public enum FoodTab: String, CaseIterable, Identifiable, Sendable {
    case recents, favorites, meals

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .recents: "Recents"
        case .favorites: "Favorites"
        case .meals: "Quick meals"
        }
    }
}

extension Sequence {
    /// A–Z by name, capitals and accents aside.
    func byName(_ name: (Element) -> String) -> [Element] {
        sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }
}

/// The starred foods, A–Z, and the star on every food row (Track Food, My Foods). The web app shows the same list.
@MainActor
@Observable
public final class FavoriteFoods {
    public static let none = "Tap the star on any food to keep it here."

    public private(set) var foods: [Food] = []
    @ObservationIgnored private let api: APIClient

    public init(api: APIClient) { self.api = api }

    func show(_ list: [Food]) { foods = list.byName(\.name) }

    /// RecipeHub recipes live in RecipeHub: no star.
    public static func canStar(_ food: Food) -> Bool { food.kind == "cache" || food.kind == "user_food" }

    /// The same food: itself, or a correction and the database food it corrects (either may be what's stored).
    private static func same(_ a: Food, _ b: Food) -> Bool {
        func base(_ f: Food) -> Int? { f.kind == "cache" ? f.id : f.baseCacheId }
        return a.ref == b.ref || (base(a) != nil && base(a) == base(b))
    }

    public func isOn(_ food: Food) -> Bool { foods.contains { Self.same($0, food) } }

    /// On → stored; off → removed however it's stored. Shown at once; put back if the server says no (returns why).
    public func toggle(_ food: Food) async -> String? {
        let before = foods
        let stored = foods.filter { Self.same($0, food) }
        show(stored.isEmpty ? [food] + foods : foods.filter { !Self.same($0, food) })
        do {
            if stored.isEmpty {
                _ = try await api.send(FoodAPI.addFavorite(food))
            } else {
                var sent = Set<String>()
                for f in stored + [food] {
                    var refs = [(f.kind, f.id)]
                    if let base = f.baseCacheId { refs.append(("cache", base)) }
                    for (kind, id) in refs where sent.insert("\(kind):\(id)").inserted {
                        _ = try await api.send(FoodAPI.removeFavorite(kind: kind, id: id))
                    }
                }
            }
            return nil
        } catch {
            foods = before
            return (error as? APIError)?.message ?? error.localizedDescription
        }
    }
}
