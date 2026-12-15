import ByteSizeKit
import SwiftUI

/// The account's units and the search's source chips, for Track Food's screens opened outside the (+) menu (CR-3).
struct TrackTools {
    let units: Units
    let sources: SourceFilter
}

private struct TrackToolsKey: EnvironmentKey {
    static let defaultValue: TrackTools? = nil
}

private struct IngredientPickerKey: EnvironmentKey {
    static let defaultValue: IngredientPicker? = nil
}

extension EnvironmentValues {
    /// Set once for the signed-in app.
    var trackTools: TrackTools? {
        get { self[TrackToolsKey.self] }
        set { self[TrackToolsKey.self] = newValue }
    }

    /// Set inside Add ingredient (CR-3): Track Food's screens put what's picked into the recipe or quick meal being
    /// edited, after Choose an amount, instead of logging it. No meal bar, no + or Add all.
    var ingredientPicker: IngredientPicker? {
        get { self[IngredientPickerKey.self] }
        set { self[IngredientPickerKey.self] = newValue }
    }
}

/// Add ingredient / Add food in the recipe and quick meal editors (CR-3, 2026-12-15): Track Food's own screen
/// (search or a barcode, Photo · Scan · Describe, the tabs) in its "for a recipe" mode.
struct AddIngredientView: View {
    let title: String
    @State private var picker: IngredientPicker
    let close: () -> Void
    @Environment(\.trackTools) private var tools
    @Environment(\.palette) private var palette

    init(title: String, make: () -> IngredientPicker, close: @escaping () -> Void) {
        self.title = title
        _picker = State(initialValue: make())
        self.close = close
    }

    var body: some View {
        TrackFoodSheet(model: picker.track, sources: tools?.sources ?? SourceFilter(defaults: .standard, account: "ingredients"),
                       scan: picker.scan, estimate: picker.estimate, units: tools?.units ?? .metric, close: close)
            .environment(\.ingredientPicker, picker)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let message = picker.message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(palette.color("error"))
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(palette.color("container"))
                        .accessibilityIdentifier("ingredientMessage")
                }
            }
    }
}
