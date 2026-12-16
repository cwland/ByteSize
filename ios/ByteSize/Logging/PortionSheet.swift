import ByteSizeKit
import SwiftUI

/// How much to log: a serving, an amount, a fraction and the meal (pills at the bottom), with an ≈ calorie preview.
struct PortionSheet: View {
    @Bindable var portion: PortionModel
    /// Logs it; true closes the sheet.
    let onLog: () async -> Bool
    var message: String?
    /// Pushed onto a navigation stack (Track Food, where a sheet can't open over an active search) rather than a sheet.
    var pushed = false
    struct Bookmark {
        let isOn: Bool
        let toggle: () async -> Void
    }
    var bookmark: Bookmark?
    /// About a RecipeHub recipe: out of date, RecipeHub unavailable, or no nutrition yet.
    var note: String?
    /// "Estimate with AI" for a RecipeHub recipe with no nutrition (nil hides it).
    var estimate: (() async -> Void)?
    /// Take another photo / Scan again: the AI or the scan got it wrong (R1).
    struct Again {
        let title: String
        let action: () -> Void
    }
    var again: Again?
    /// The food's brand under its name; a restaurant's as its tag.
    var brand: String? = nil
    var restaurant = false
    /// A saved recipe (CR-1): its ingredients (nil while loading) and Edit, which opens the recipe editor.
    struct Recipe {
        let items: [EditItem]?
        let message: String?
        let editor: () -> AnyView
    }
    var recipe: Recipe?
    @State private var editingRecipe = false
    /// Room for the tab bar under a screen pushed inside a tab (My Foods): Log and the pills sit above the raised (+).
    @Environment(\.tabBarClearance) private var tabBarClearance
    @State private var estimating = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var logging = false
    @State private var askingBig = false
    @State private var wheelOpen = false

    private var logButton: some View {
        Button {
            if portion.isBig { askingBig = true } else { log() }
        } label: {
            AddButtonLabel(title: AddedNotice.buttonTitle(meal: portion.meal), busy: logging)
        }
        .disabled(!portion.canLog || logging)
        .accessibilityIdentifier("logButton")
    }

    private func log() {
        logging = true
        Haptics.pressed()
        Task {
            let ok = await onLog()
            logging = false
            if ok {
                Haptics.added(meal: portion.meal)
                dismiss() // a sheet closes; pushed (Track Food), it goes back to the search
            }
        }
    }

    var body: some View {
        if pushed {
            form
        } else {
            NavigationStack { form }
                .presentationDetents([.medium, .large])
        }
    }

    private var form: some View {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Text(portion.icon).font(.largeTitle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(portion.name).font(.headline)
                            if brand != nil { BrandLine(brand: brand, restaurant: restaurant, detail: "") }
                        }
                        Spacer()
                        // ≈: the server's numbers rule once it's logged
                        Text(portion.previewCalories.map { "≈ \($0) cal" } ?? "—")
                            .font(.headline)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(palette.color("subtle"))
                            .accessibilityLabel(portion.previewCalories.map { "About \($0) calories" } ?? "Enter an amount")
                            .accessibilityIdentifier("previewCalories")
                    }
                }
                if note != nil || estimate != nil {
                    Section {
                        if let note {
                            Text(note).font(.subheadline).foregroundStyle(palette.color("subtle")).accessibilityIdentifier("recipeNote")
                        }
                        if let estimate {
                            Button {
                                estimating = true
                                Task { await estimate(); estimating = false }
                            } label: {
                                HStack(spacing: 8) {
                                    if estimating { ProgressView() } else { Image(systemName: "sparkles").accessibilityHidden(true) }
                                    Text(estimating ? "Estimating…" : "Estimate with AI")
                                }
                            }
                            .disabled(estimating)
                            .accessibilityIdentifier("estimateRecipe")
                        }
                    }
                }
                Section {
                    ServingRow(portion: portion, open: $wheelOpen)
                }
                if let recipe { RecipeIngredientsSection(recipe: recipe) }
                NutritionSection(portion: portion)
                if let message {
                    Section { Text(message).foregroundStyle(palette.color("error")) }
                }
            }
            .alert(BigAmount.question(calories: portion.previewCalories ?? 0, name: portion.name), isPresented: $askingBig) {
                Button("Change", role: .cancel) {}
                Button("Log it") { log() }
            }
            .navigationTitle("Track")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $editingRecipe) { recipe?.editor() }
            .toolbar {
                if recipe != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { editingRecipe = true }.accessibilityIdentifier("editRecipe")
                    }
                }
                if !pushed {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                if let bookmark {
                    ToolbarItem(placement: .primaryAction) {
                        Button { Task { await bookmark.toggle() } } label: {
                            Image(systemName: bookmark.isOn ? "star.fill" : "star")
                        }
                        .accessibilityLabel(bookmark.isOn ? "Remove from Favorites" : "Add to Favorites")
                        .accessibilityIdentifier("bookmark")
                    }
                }
            }
            // The meal as pills and Log at the bottom, in reach of a thumb (with "Scan again" after a scan or photo)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    MealPills(meal: $portion.meal)
                    logButton
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    if let again {
                        Button(action: again.action) { Text(again.title).frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .accessibilityIdentifier("again")
                    }
                }
                .padding(.horizontal)
                .padding(.top, 10)
                .padding(.bottom, 10 + tabBarClearance)
                .background(palette.color("page"))
            }
    }
}

private struct TabBarClearanceKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// How much of the bottom the tab bar covers: set on the tabs' navigation, so screens pushed there keep clear of it.
    var tabBarClearance: CGFloat {
        get { self[TabBarClearanceKey.self] }
        set { self[TabBarClearanceKey.self] = newValue }
    }
}

/// Breakfast · Lunch · Dinner · Snack in one rounded bar, the chosen one green (2026-12-07, the owner's picture): at the
/// top of every screen that adds food, and above Add on the amount screen. Green in every theme, dark enough for white text.
struct MealPills: View {
    @Binding var meal: Meal

    var body: some View {
        PillBar(label: "Meal", pills: Meal.allCases.filter(\.addable).map { m in
            PillBar.Pill(id: "mealPill-\(m.rawValue)", title: m == .snacks ? "Snack" : m.title, on: m == meal) { meal = m }
        })
    }
}

/// Choices in one rounded bar, the chosen one green.
struct PillBar: View {
    struct Pill: Identifiable {
        let id: String
        let title: String
        let on: Bool
        let pick: () -> Void
    }

    let label: String
    let pills: [Pill]
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(pills) { pill in
                Button(action: pill.pick) {
                    Text(pill.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(pill.on ? Color.white : palette.color("ink"))
                        .background(pill.on ? Color(hex: "#3b7d24") : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(pill.id)
                .accessibilityAddTraits(pill.on ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(palette.color("container"), in: Capsule())
        .overlay(Capsule().strokeBorder(palette.color("line")))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

enum Haptics {
    static func logged() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    /// Every add (2026-12-01): the success buzz and "Added to <Meal>" above every screen.
    @MainActor static func added(meal: Meal, count: Int = 1) {
        logged()
        AddedToastWindow.setShowing(true) // its window is hidden between adds
        AddedNotice.shared.show(meal: meal, count: count)
    }
    static func scanned() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    /// The moment an add is pressed (2026-12-09): a light tick, before the server answers.
    static func pressed() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}

/// A food in a list: icon, name, brand and ≈ calories per serving.
struct FoodRow: View {
    let icon: String
    let name: String
    let brand: String?
    let detail: String
    var restaurant = false
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            Text(icon).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(palette.color("ink"))
                BrandLine(brand: brand, restaurant: restaurant, detail: detail)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    init(icon: String, name: String, brand: String?, detail: String, restaurant: Bool = false) {
        self.icon = icon
        self.name = name
        self.brand = brand
        self.detail = detail
        self.restaurant = restaurant
    }

    init(food: Food) {
        icon = food.icon
        name = food.name
        brand = food.brand
        restaurant = food.isRestaurant
        let serving = food.servings.first?.label ?? "serving"
        detail = food.isCulury && food.nutrients.values.isEmpty ? "RecipeHub recipe · \(serving)"
            : "≈ " + PortionModel.rowDetail(food)
    }
}

/// The portion screen for a food: makes (and keeps) its own portion, so it never opens empty.
/// What a saved recipe's Track screen needs for its ingredients and Edit (CR-1).
struct RecipeTools {
    let detail: (Int) -> RecipeDetailModel
    let editor: (Int) -> RecipeEditorModel
    let ingredients: (@escaping (Food) -> Bool, @escaping ([EditItem]) -> Void) -> IngredientPicker
    /// After a save: lists showing the recipe reload.
    var saved: () -> Void = {}
}

struct FoodPortionView: View {
    @State private var food: Food
    /// A saved recipe's tools (CR-1); nil keeps the plain Track screen.
    var recipeTools: RecipeTools?
    @State private var recipeDetail: RecipeDetailModel?
    var pushed = false
    var message: String?
    /// Where the bookmark lives (Track Food's favorites); nil hides it.
    var favorites: TrackFoodModel?
    let log: (Food, PortionModel) async -> Bool
    var again: PortionSheet.Again?
    @State private var portion: PortionModel
    private let meal: Meal

    init(food: Food, meal: Meal, pushed: Bool = false, message: String? = nil, favorites: TrackFoodModel? = nil, again: PortionSheet.Again? = nil,
         recipe: RecipeTools? = nil, log: @escaping (Food, PortionModel) async -> Bool) {
        self.again = again
        recipeTools = food.isOwnRecipe ? recipe : nil
        _food = State(initialValue: food)
        self.meal = meal
        self.pushed = pushed
        self.message = message
        self.favorites = favorites
        self.log = log
        _portion = State(initialValue: PortionModel(food: food, meal: meal))
    }

    /// A RecipeHub recipe with no nutrition: the AI's guess for one serving replaces it here (amount and meal kept).
    private var estimate: (() async -> Void)? {
        guard let favorites, food.isCulury, favorites.recipeNeedsEstimate else { return nil }
        return {
            guard let estimated = await favorites.estimateRecipe(food) else { return }
            let next = PortionModel(food: estimated, meal: portion.meal)
            next.choice = portion.choice
            next.whole = portion.whole
            next.fraction = portion.fraction
            food = estimated
            portion = next
        }
    }

    private var bookmark: PortionSheet.Bookmark? {
        guard let favorites, food.isLoggable, food.kind == "cache" || food.kind == "user_food" else { return nil }
        return PortionSheet.Bookmark(isOn: favorites.isFavorite(food)) { await favorites.toggleFavorite(food) }
    }

    var body: some View {
        // The model's message read here, so a failed bookmark or log shows while this screen is open
        PortionSheet(portion: portion, onLog: { await log(food, portion) }, message: favorites?.message ?? message, pushed: pushed, bookmark: bookmark,
                     note: food.isCulury ? favorites?.recipeNote : nil, estimate: estimate, again: again,
                     brand: food.brand, restaurant: food.isRestaurant, recipe: recipe)
            .task {
                guard let recipeTools, recipeDetail == nil else { return }
                let detail = recipeTools.detail(food.id)
                recipeDetail = detail
                await detail.load()
            }
    }

    /// A saved recipe's ingredients and Edit (CR-1); after a save its ingredients and numbers reload here.
    private var recipe: PortionSheet.Recipe? {
        guard let recipeTools else { return nil }
        return PortionSheet.Recipe(items: recipeDetail?.items, message: recipeDetail?.message) {
            AnyView(RecipeEditorView(model: recipeTools.editor(food.id), ingredients: recipeTools.ingredients) {
                recipeTools.saved()
                Task { await reload() }
            })
        }
    }

    private func reload() async {
        guard let recipeDetail else { return }
        await recipeDetail.load()
        guard let saved = recipeDetail.food else { return }
        let next = PortionModel(food: saved, meal: portion.meal)
        next.choice = portion.choice
        next.whole = portion.whole
        next.fraction = portion.fraction
        food = saved
        portion = next
    }
}

/// A saved recipe's ingredients on its Track screen (CR-1 R1.1): name, amount and calories each.
private struct RecipeIngredientsSection: View {
    let recipe: PortionSheet.Recipe
    @Environment(\.palette) private var palette

    var body: some View {
        Section("Ingredients") {
            if let items = recipe.items {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        Text(item.icon).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(palette.color(item.available ? "ink" : "subtle"))
                            Text(item.amountText).font(.caption).foregroundStyle(palette.color("subtle"))
                        }
                        Spacer()
                        Text("\(item.calories) cal").monospacedDigit().foregroundStyle(palette.color("subtle"))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("ingredient-\(item.name)")
                }
                if items.isEmpty { Text("No ingredients yet").foregroundStyle(palette.color("subtle")) }
            } else if let message = recipe.message {
                Text(message).foregroundStyle(palette.color("error"))
            } else {
                ProgressView()
            }
        }
    }
}
