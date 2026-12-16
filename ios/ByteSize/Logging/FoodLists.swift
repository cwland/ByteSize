import ByteSizeKit
import SwiftUI

/// What a food list opened: its own type, so a screen can push it beside its other food screens.
struct OpenedFood: Identifiable, Hashable {
    let food: Food
    var id: String { food.ref }
}

/// Recents · Favorites · Quick meals · Recipes · My Foods and the chosen one's foods, A–Z (2026-12-07; CR-2): the same
/// on Track, Scan, Photo and Describe. Sections, for a List or Form. The meal is the screen's meal bar.
struct FoodLists: View {
    @Bindable var model: TrackFoodModel
    let units: Units
    @Binding var opened: OpenedFood?
    @State private var addingAll = false
    @Environment(\.palette) private var palette
    /// Add ingredient (CR-3): no + or Add all (they log); only what can go in.
    @Environment(\.ingredientPicker) private var picking

    var body: some View {
        if let message = model.message {
            Text(message).foregroundStyle(palette.color("error")).accessibilityIdentifier("trackMessage")
        }
        Section {
            FoodTabs(tab: $model.tab)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .task(id: model.tab) { await model.loadTabFoods() }
        }
        switch model.tab {
        case .recents:
            yesterday
            FoodSection(title: "Recently tracked", foods: model.recent, model: model, opened: $opened)
            if model.yesterday.isEmpty, model.recent.isEmpty { empty("Foods you log show up here.") }
        case .favorites:
            FoodSection(title: "Favorites", foods: model.favorites, model: model, opened: $opened)
            if model.favorites.isEmpty { empty(FavoriteFoods.none) }
        case .meals:
            FoodSection(title: "Quick meals", foods: model.quickMeals ?? [], model: model, opened: $opened)
            if model.quickMeals?.isEmpty == true { empty("No quick meals yet. Make one in My Foods.") }
        case .recipes:
            FoodSection(title: "Recipes", foods: model.recipes ?? [], model: model, opened: $opened)
            if model.recipes?.isEmpty == true { empty("No recipes yet. Make one in My Foods.") }
        case .mine:
            FoodSection(title: "My Foods", foods: model.myFoods ?? [], model: model, opened: $opened)
            if model.myFoods?.isEmpty == true { empty("No foods yet. Make one in My Foods.") }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(palette.color("subtle"))
    }

    /// Yesterday's entries in this meal, exactly as logged: + copies one, Add all copies them all.
    @ViewBuilder
    private var yesterday: some View {
        let items = picking.map { p in model.yesterday.filter { $0.food.map(p.canUse) ?? false } } ?? model.yesterday
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    HStack {
                        Button {
                            guard let food = item.food else { return }
                            if let picking, food.isQuickMeal {
                                Task { await picking.addMeal(food) }
                            } else if food.isLoggable {
                                model.open(food, into: $opened)
                            }
                        } label: {
                            FoodRow(icon: item.entry.icon, name: item.entry.name, brand: item.entry.brand,
                                    detail: "\(item.entry.amountText(units: units)) · \(Int(item.entry.calories.rounded())) cal",
                                    restaurant: item.entry.isRestaurant)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("food-\(item.entry.name)")
                        if let food = item.food { FoodStar(food: food, model: model) }
                        if picking == nil {
                            QuickAddButton(name: item.entry.name) {
                                guard await model.copyYesterday(item) else { return false }
                                Haptics.added(meal: model.meal)
                                return true
                            }
                        }
                    }
                    .contextMenu {
                        RestaurantMenu(brand: item.entry.brand, restaurant: item.entry.isRestaurant) { brand, on in
                            Task { await model.markRestaurant(brand: brand, on) }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Same as yesterday")
                    Spacer()
                    if picking == nil { addAllButton }
                }
            }
        }
    }

    private var addAllButton: some View {
        Button {
            guard !addingAll else { return }
            addingAll = true
            Haptics.pressed()
            Task {
                let n = model.yesterday.count
                if await model.logAllYesterday() { Haptics.added(meal: model.meal, count: n) }
                addingAll = false
            }
        } label: {
            HStack(spacing: 6) {
                if addingAll { ProgressView().controlSize(.mini) }
                Text("Add all")
            }
        }
            .font(.subheadline.bold())
            .textCase(nil)
            .accessibilityLabel("Add all of yesterday's \(model.meal.title)")
            .accessibilityIdentifier("logAllYesterday")
    }
}

/// A titled list of foods, each with its star and +; tapping one opens it. Nothing when there are none.
struct FoodSection: View {
    let title: String
    let foods: [Food]
    let model: TrackFoodModel
    @Binding var opened: OpenedFood?
    /// Add ingredient (CR-3): only what can go in; a quick meal puts in its foods; no + (it logs).
    @Environment(\.ingredientPicker) private var picking

    var body: some View {
        let shown = picking.map { p in foods.filter(p.canUse) } ?? foods
        if !shown.isEmpty {
            Section(title) {
                ForEach(shown, id: \.ref) { food in
                    HStack {
                        Button {
                            if let picking, food.isQuickMeal {
                                Task { await picking.addMeal(food) }
                            } else {
                                model.open(food, into: $opened)
                            }
                        } label: { FoodRow(food: food) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("food-\(food.name)")
                        FoodStar(food: food, model: model)
                        if picking == nil {
                            QuickAddButton(name: food.name) {
                                // A RecipeHub recipe with no nutrition yet opens instead: it needs an estimate, or to be tracked as unknown
                                if food.isCulury, food.nutrients.values.isEmpty {
                                    model.open(food, into: $opened)
                                    return false
                                }
                                guard await model.quickLog(food) else { return false }
                                Haptics.added(meal: model.meal)
                                return true
                            }
                        }
                    }
                    .contextMenu {
                        RestaurantMenu(brand: food.brand, restaurant: food.isRestaurant) { brand, on in
                            Task { await model.markRestaurant(brand: brand, on) }
                        }
                    }
                }
            }
        }
    }
}

struct FoodStar: View {
    let food: Food
    let model: TrackFoodModel

    var body: some View {
        if FavoriteFoods.canStar(food) {
            FavoriteButton(name: food.name, isOn: model.isFavorite(food)) { await model.toggleFavorite(food) }
        }
    }
}

extension TrackFoodModel {
    /// Opens a food's screen; a RecipeHub recipe is read live first (as the web does).
    func open(_ food: Food, into opened: Binding<OpenedFood?>) {
        guard food.isCulury else {
            opened.wrappedValue = OpenedFood(food: food)
            return
        }
        Task { opened.wrappedValue = OpenedFood(food: await openRecipe(food)) }
    }
}

extension View {
    /// The screen of a food opened from a list: its amount, or a quick meal's foods. Pushed, not a sheet: iOS won't
    /// open a sheet over an active search. `onLogged`: its amount was logged (the screen then goes back by itself).
    func openedFood(_ opened: Binding<OpenedFood?>, model: TrackFoodModel, onLogged: @escaping () -> Void = {}) -> some View {
        modifier(OpenedFoodDestination(opened: opened, model: model, onLogged: onLogged))
    }

    /// The meal bar at the top of a screen that adds food.
    func mealBar(_ meal: Binding<Meal>) -> some View { modifier(MealBarOnTop(meal: meal)) }
}

/// A pushed screen takes its environment from the navigation stack, not from where it was pushed: Add ingredient's
/// picker is handed on by hand (CR-3).
private struct OpenedFoodDestination: ViewModifier {
    @Binding var opened: OpenedFood?
    let model: TrackFoodModel
    let onLogged: () -> Void
    @Environment(\.ingredientPicker) private var picking

    func body(content: Content) -> some View {
        content.navigationDestination(item: $opened) { pick in
            OpenedFoodScreen(pick: pick, model: model, onLogged: onLogged)
                .environment(\.ingredientPicker, picking)
        }
    }
}

/// What a list opened: Choose an amount for the recipe being edited (CR-3), a quick meal's foods, or the food's amount.
private struct OpenedFoodScreen: View {
    let pick: OpenedFood
    let model: TrackFoodModel
    let onLogged: () -> Void
    @Environment(\.ingredientPicker) private var picking

    var body: some View {
        if let picking {
            PickAmountView(food: pick.food) { picking.add($0) }
        } else if pick.food.isQuickMeal {
            QuickMealView(model: model.quickMeal(pick.food))
        } else {
            // A saved recipe lists its ingredients and has Edit (CR-1); a save reloads the Recipes tab
            FoodPortionView(food: pick.food, meal: model.meal, pushed: true, message: model.message, favorites: model,
                            recipe: RecipeTools(detail: { model.recipeDetail(id: $0) }, editor: { model.recipeEditor(id: $0) }, ingredients: model.ingredientPicker) {
                                Task { await model.loadTabFoods() }
                            }) { food, portion in
                let ok = await model.log(food, portion: portion)
                if ok { onLogged() }
                return ok
            }
        }
    }
}

private struct MealBarOnTop: ViewModifier {
    @Binding var meal: Meal
    @Environment(\.palette) private var palette
    /// Add ingredient (CR-3): an ingredient has no meal.
    @Environment(\.ingredientPicker) private var picking

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if picking == nil {
                MealPills(meal: $meal)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(palette.color("page"))
            }
        }
    }
}
