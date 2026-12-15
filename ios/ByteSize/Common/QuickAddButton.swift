import ByteSizeKit
import SwiftUI

/// The + on every food row (2026-12-01): one tap adds it; the circle turns to a ✓ for a moment once it worked.
/// `add` does the adding (and the "Added to …" message) and says whether it worked.
/// 2026-12-09: the tap shows at once (a light tick, the + shrinks and fades, a spinner if the server is slow).
struct QuickAddButton: View {
    let name: String
    let add: () async -> Bool
    @State private var added = false
    @State private var busy = false
    @State private var slow = false
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Haptics.pressed()
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                if busy { slow = true }
            }
            Task {
                let ok = await add()
                busy = false
                slow = false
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
                .opacity(slow ? 0 : busy ? 0.35 : 1)
                .scaleEffect(busy ? 0.8 : 1)
                .overlay { if slow { ProgressView().controlSize(.small) } }
                .animation(.easeOut(duration: 0.12), value: busy)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(added ? "Added \(name)" : "Add \(name)")
        .accessibilityIdentifier("quickAdd-\(name)")
    }
}

/// The words on a full-width Add button; a spinner beside them while the add is on its way (2026-12-09).
struct AddButtonLabel: View {
    let title: String
    let busy: Bool

    var body: some View {
        HStack(spacing: 8) {
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Text(title).bold()
            Spacer()
        }
    }
}

/// The star on every food row (2026-12-07): one tap makes it a favorite, another takes it off.
struct FavoriteButton: View {
    let name: String
    let isOn: Bool
    let toggle: () async -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button { Task { await toggle() } } label: {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.title3)
                .foregroundStyle(palette.color(isOn ? "warning" : "subtle"))
                .frame(width: 40, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isOn ? "Remove \(name) from favorites" : "Add \(name) to favorites")
        .accessibilityIdentifier("star-\(name)")
    }
}

/// Recents · Favorites · Quick meals · Recipes · My Foods: a row of chips that scrolls sideways, in the My Foods
/// filter style (CR-2 R2.1); the chosen one is filled.
struct FoodTabs: View {
    @Binding var tab: FoodTab
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FoodTab.allCases) { t in
                        let on = t == tab
                        Button(t.title) { tab = t }
                            .buttonStyle(.bordered)
                            .tint(on ? palette.color("primary") : palette.color("subtle"))
                            .lineLimit(1)
                            .id(t)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("foodTab-\(t.rawValue)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .onChange(of: tab) { _, now in withAnimation { scroller.scrollTo(now, anchor: .center) } }
        }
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
