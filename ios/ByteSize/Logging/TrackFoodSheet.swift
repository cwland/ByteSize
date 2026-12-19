import ByteSizeKit
import SwiftUI

/// Track Food: type to search (or a barcode's digits). With the field empty: the Recents (Same as
/// yesterday, Recently tracked), Favorites and Quick meals tabs, each food with a star and a + that logs it at once;
/// tapping a row opens the wheels.
struct TrackFoodSheet: View {
    @Bindable var model: TrackFoodModel
    /// The source chips and the Sources row (open or closed), remembered for this sign-in.
    @Bindable var sources: SourceFilter
    /// The hub (SPEC-08): Photo, Scan and Describe open inside Track Food, in its meal.
    let scan: ScanModel
    @Bindable var estimate: EstimateModel
    let units: Units
    let close: () -> Void
    @State private var picked: OpenedFood?
    @State private var hub: QuickAction?
    /// Our own field, not .searchable: the bar then holds only the title and Close, built from the first frame.
    @FocusState private var searchFocused: Bool
    /// The keyboard comes up when Track Food opens; coming back from Scan, Photo, Describe or an amount screen leaves
    /// it down (TF2). After logging it comes up again for the next food (SPEC-16).
    @State private var focusedOnce = false
    /// A food was just logged on the screen being left (an amount screen, Photo or Describe): coming back, the
    /// keyboard comes up for the next one (SPEC-16). Backing out without logging leaves it down (TF2 review).
    @State private var justLogged = false
    @Environment(\.palette) private var palette
    /// Add ingredient (CR-3): the same screen, without the meal bar.
    @Environment(\.ingredientPicker) private var picking

    var body: some View {
        List {
            if model.query.trimmingCharacters(in: .whitespaces).count < 2 {
                FoodLists(model: model, units: units, opened: $picked)
            } else {
                if model.searching { HStack { Spacer(); ProgressView(); Spacer() } }
                if let message = model.message {
                    Text(message).foregroundStyle(palette.color("subtle")).accessibilityIdentifier("trackMessage")
                }
                if let found = model.answer {
                    sourcesRow // only with results to choose from (2026-12-07)
                    let view = sources.view(of: found)
                    ForEach(view.errors, id: \.source) { error in
                        Label(error.message, systemImage: "exclamationmark.triangle").foregroundStyle(palette.color("subtle")).accessibilityIdentifier("sourceError")
                    }
                    if let hint = view.hint { hintRow(hint) }
                    ForEach(view.groups) { group in FoodSection(title: group.label, foods: group.foods, model: model, opened: $picked) } // + on every result (2026-12-01)
                }
            }
        }
        .listSectionSpacing(8)
        .contentMargins(.top, 0, for: .scrollContent)
        // Search and tools stay put at the top (as the mockup), snug under the title; results scroll beneath
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                if picking == nil { MealPills(meal: $model.meal) }
                searchField
                hubButtons
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 4)
            .background(palette.color("page"))
        }
        // First open: ready to type. Back from logging somewhere (SPEC-16): ready again, once the search has slid back
        // in (a focus request during the slide is ignored). Back without logging: left down (TF2).
        .onAppear {
            guard !focusedOnce else { return }
            focusedOnce = true
            searchFocused = true
        }
        .task { await model.load() }
        .task(id: model.query) {
            // A short pause so each keystroke doesn't send a search
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.search()
        }
        .onChange(of: model.meal) { Task { await model.load() } }
        .onChange(of: picked) { _, now in
            if now == nil { refocusAfterALog() }
            if now != nil {
                model.clearMessage() // an old error isn't about the food being opened
                searchFocused = false // back without logging: the keyboard stays down (TF2)
            }
        }
        // Handed on by hand: a pushed screen doesn't inherit Add ingredient's picker from here (CR-3)
        .navigationDestination(item: $hub) { action in hubScreen(action).environment(\.ingredientPicker, picking) }
        // One meal for the whole hub: Photo and Describe use Track Food's, and a change there comes back
        .onChange(of: hub) { _, now in
            if now != nil { searchFocused = false } // leaving: SwiftUI would hand the focus back on return (TF2)
            if now == nil { refocusAfterALog() }
            if now == .photo || now == .describe { estimate.meal = model.meal }
        }
        .onChange(of: estimate.meal) { _, meal in if hub != nil { model.meal = meal } }
        // SPEC-16: after logging, back to an empty search for the next food (Close leaves)
        .openedFood($picked, model: model) { justLogged = true }
    }

    /// Back on the search after a log: the keyboard comes up for the next food, once the slide back has finished.
    private func refocusAfterALog() {
        guard justLogged else { return }
        justLogged = false
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            searchFocused = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.color("subtle")).accessibilityHidden(true)
            TextField("Search foods or type a barcode", text: $model.query)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("trackSearch")
            if !model.query.isEmpty {
                Button { model.query = ""; KeyboardCloser.keepOpen() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.color("subtle"))
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(palette.color("container"), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.color("line")))
    }

    /// Slim buttons, icon beside the word, in one row under the search (the mockup's option B).
    private var hubButtons: some View {
        HStack(spacing: 8) {
            ForEach([QuickAction.photo, .scan, .describe]) { action in
                Button { hub = action } label: {
                    HStack(spacing: 6) {
                        Image(systemName: action.systemImage).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                        Text(action == .photo ? "Photo" : action == .scan ? "Scan" : "Describe").font(.footnote.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(palette.color("primary"))
                    .background(palette.color("container"), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.color("line")))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(action.title)
                .accessibilityIdentifier("hub-\(action.rawValue)")
            }
        }
    }

    /// "› Show results from · 4 of 6"; open, the source chips.
    private var sourcesRow: some View {
        Section {
            Group {
                Button {
                    withAnimation(.snappy) { sources.open.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(sources.open ? 90 : 0))
                        Text(sources.summary(for: model.answer).uppercased())
                            .font(.footnote.weight(.semibold))
                            .lineLimit(2) // large text sizes wrap rather than cut off (TF2)
                            .multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(palette.color("subtle"))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sourcesToggle")
                .accessibilityValue(sources.open ? "open" : "closed")
                .accessibilityHint(sources.open ? "Hides the sources" : "Shows the sources to pick from")
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if sources.open, let found = model.answer {
                let chips = sources.view(of: found).chips
                if !chips.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(chips) { chip in chipButton(chip) }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }
        }
    }

    private func chipButton(_ chip: SourceChip) -> some View {
        Button { sources.toggle(chip.source) } label: {
            HStack(spacing: 4) {
                if chip.failed { Image(systemName: "exclamationmark.circle.fill").font(.caption2).accessibilityHidden(true) }
                Text("\(chip.source.label) \(chip.count)").font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .foregroundStyle(chip.on ? palette.color("on-primary") : palette.color("subtle"))
            .background(chip.on ? palette.color("primary") : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(chip.on ? Color.clear : palette.color("strong")))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(chip.source.label) \(chip.count)\(chip.failed ? ", couldn't be searched" : "")")
        .accessibilityValue(chip.on ? "on" : "off")
        .accessibilityAddTraits(chip.on ? .isSelected : [])
        .accessibilityIdentifier("source-\(chip.source.rawValue)")
    }

    /// The sources on found nothing; one that's off did: one tap turns it on.
    private func hintRow(_ hint: SourceHint) -> some View {
        let where_ = hint.names.isEmpty ? "Every source is off" : "Nothing in \(hint.names.formatted(.list(type: .and)))"
        return Button { sources.toggle(hint.more.source) } label: {
            Text("\(where_) — \(hint.more.source.label) has \(hint.more.count). Show them")
                .foregroundStyle(palette.color("link"))
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("sourceHint")
    }

    /// Back to the search with "Logged …" (Photo, Describe); Scan stays on its camera (SPEC-16).
    @ViewBuilder
    private func hubScreen(_ action: QuickAction) -> some View {
        let back: (String) -> Void = { name in
            justLogged = true
            hub = nil
            Task { await model.loggedElsewhere(name) }
        }
        Group {
            switch action {
            case .scan: ScanSheet(model: scan, track: model, units: units, close: { hub = nil })
            case .photo: PhotoSheet(model: estimate, track: model, onLogged: back)
            case .describe: DescribeSheet(model: estimate, track: model, units: units, onLogged: back)
            case .track: EmptyView()
            }
        }
        .navigationTitle(action.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close", action: close) } } // leaves the whole sheet
    }
}

/// Chips that wrap onto the next line when the row is full (also the Dashboard chart widgets' chips and legends).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { $0.isFinite ? $0 : widest } ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = fitted(subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// A chip's own size, but never wider than the row (huge text sizes): it wraps inside instead of running off.
    private func fitted(_ view: LayoutSubview, width: CGFloat) -> CGSize {
        let natural = view.sizeThatFits(.unspecified)
        guard width.isFinite, natural.width > width else { return natural }
        return view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = fitted(subviews[index], width: width)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].items.isEmpty { rows.append(Row()) }
            var row = rows[rows.count - 1]
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
