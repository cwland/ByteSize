import ByteSizeKit
import SwiftUI
import UIKit

private struct AmountEntryKey: EnvironmentKey {
    static let defaultValue: AmountEntry = .wheels
}

extension EnvironmentValues {
    /// Wheels or Type it (Profile › Amount entry), for every amount on this phone.
    var amountEntry: AmountEntry {
        get { self[AmountEntryKey.self] }
        set { self[AmountEntryKey.self] = newValue }
    }
}

private struct FoodListsKey: EnvironmentKey {
    static let defaultValue = FoodListScreens()
}

extension EnvironmentValues {
    /// Where the food lists show besides Track Food (Profile › Show food lists on), on this phone.
    var foodLists: FoodListScreens {
        get { self[FoodListsKey.self] }
        set { self[FoodListsKey.self] = newValue }
    }
}

/// The amount as this phone sets it: the three wheels, or a number box and a unit button.
struct AmountInput: View {
    @Bindable var portion: PortionModel
    /// Typed: the box takes the keyboard at once, its number selected (the Serving row was just tapped).
    var autoFocus = false
    @Environment(\.amountEntry) private var entry

    var body: some View {
        switch entry {
        case .wheels: AmountWheel(portion: portion)
        case .typed: AmountField(portion: portion, autoFocus: autoFocus)
        }
    }
}

/// "Type it": a number box (the number pad, with Done) and the unit beside it. Tapping into the box selects the whole
/// number, so the first key typed replaces it.
struct AmountField: View {
    @Bindable var portion: PortionModel
    var autoFocus = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    /// Selects the box's whole number (sent to whichever text field has the keyboard: this one).
    private func selectAll() {
        DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField("Amount", text: $text)
                .keyboardType(.decimalPad)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .focused($focused)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 10).stroke(palette.color(focused ? "primary" : "line"), lineWidth: focused ? 2 : 1))
                .accessibilityLabel("Amount")
                .accessibilityIdentifier("amountField")
                .onChange(of: text) {
                    if let value = AmountText.parse(text) { portion.setAmount(value) } else if text.isEmpty { portion.setAmount(0) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in
                    // select it all, so typing replaces the number (after the field has taken the keyboard)
                    selectAll()
                }
                // and on every tap, even when the box already has the keyboard (after picking a unit)
                .simultaneousGesture(TapGesture().onEnded { if focused { selectAll() } })
            Picker("Unit", selection: $portion.choice) {
                ForEach(portion.choices, id: \.choice) { Text(portion.label(for: $0.choice)).tag($0.choice) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(minWidth: 96, minHeight: 48)
            .accessibilityLabel("Unit")
            .accessibilityIdentifier("amountUnit")
        }
        .padding(.vertical, 4)
        .onAppear {
            text = AmountText.format(portion.quantity)
            if autoFocus { focused = true }
        }
        // A wheel or the server changed the amount: show it (not while typing, which would fight the keyboard)
        .onChange(of: portion.quantity) {
            if !focused, AmountText.parse(text) != portion.quantity { text = AmountText.format(portion.quantity) }
        }
    }
}
