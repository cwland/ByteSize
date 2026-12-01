import ByteSizeKit
import SwiftUI

/// The + on every food row (2026-12-01): one tap adds it; the circle turns to a ✓ for a moment once it worked.
/// `add` does the adding (and the "Added to …" message) and says whether it worked.
struct QuickAddButton: View {
    let name: String
    let add: () async -> Bool
    @State private var added = false
    @State private var busy = false
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Task {
                let ok = await add()
                busy = false
                guard ok else { return }
                added = true
                try? await Task.sleep(for: AddedNotice.visible)
                added = false
            }
        } label: {
            Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(palette.color(added ? "success" : "primary"))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(added ? "Added \(name)" : "Add \(name)")
        .accessibilityIdentifier("quickAdd-\(name)")
    }
}

/// A full-width button for a bottom bar: filled (the main choice) or outlined.
struct BarButton: View {
    let title: String
    var systemImage: String?
    let prominent: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).bold()
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(prominent ? palette.color("on-primary") : palette.color("primary"))
            .background(prominent ? palette.color("primary") : .clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.color("primary"), lineWidth: prominent ? 0 : 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// "Custom food": the person's own food for a scanned barcode (warm, like the mockup).
struct CustomFoodTag: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let warm = scheme == .dark ? Color(hex: "#f5a35c") : Color(hex: "#8a4100")
        Text("Custom food")
            .font(.caption2.bold())
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(warm)
            .background(warm.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
    }
}
