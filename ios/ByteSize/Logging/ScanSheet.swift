import ByteSizeKit
import SwiftUI

/// Scan Food: the live barcode reader (or a typed barcode); a barcode nobody knows yet → photograph its label →
/// check what the AI read → saved as the person's food with that barcode → log a portion.
struct ScanSheet: View {
    let model: ScanModel
    @Bindable var track: TrackFoodModel
    let units: Units
    let close: () -> Void
    @State private var typed = ""
    @State private var portionFood: Food?
    /// A food opened from the lists under the camera.
    @State private var opened: OpenedFood?
    @State private var cameraFailed = false
    /// "Enter it myself": the food editor, with the barcode and what was typed filled in.
    @State private var manual: FoodEditorModel?
    /// Read the label again: the note typed under the review.
    @State private var labelNote = ""
    @Environment(\.palette) private var palette
    @Environment(\.foodLists) private var lists
    /// Add ingredient (CR-3): a scanned food goes to Choose an amount and into the recipe; nothing is logged.
    @Environment(\.ingredientPicker) private var picking

    var body: some View {
        Group {
            if case .review(let draft, _) = model.step {
                Form {
                    if let message = model.message {
                        Section { Text(message).foregroundStyle(palette.color("error")) }
                    }
                    if picking != nil {
                        // Add ingredient (CR-3): saved as the person's food, then its amount for the recipe
                        LabelReview(draft: draft, saveTitle: "Save & choose amount") { edited in
                            await model.save(edited)
                            if case .saved(let food) = model.step { portionFood = food }
                        }
                    } else {
                        // Save & add, or Save only (2026-12-01); a retake is a new label photo
                        LabelReview(draft: draft, addTitle: AddedNotice.buttonTitle(meal: track.meal), onAdd: { edited in
                            if await model.saveAndAdd(edited, add: { await track.quickLog($0) }) { Haptics.added(meal: track.meal) }
                        }, saveTitle: "Save only") { edited in await model.save(edited) }
                    }
                    // 2026-12-01: the AI read it wrong — the same label photo again, with a note
                    RetryNoteSection(note: $labelNote, title: "Read the label again", busy: false) {
                        await model.readLabelAgain(note: labelNote)
                        if model.message == nil { labelNote = "" } // kept to try again when it didn't work
                    }
                }
            } else if case .creating(let code) = model.step {
                CreateCustomFoodView(model: model, code: code) { manual = model.foodEditor() }
            } else if case .scanning = model.step, lists.scan {
                // The camera stays put; the foods scroll under it (2026-12-07)
                VStack(spacing: 10) {
                    stepView.padding(.horizontal, 16)
                    typeBarcode.padding(.horizontal, 16)
                    List { FoodLists(model: track, units: units, opened: $opened) }
                        .listSectionSpacing(8)
                        .contentMargins(.top, 0, for: .scrollContent)
                        .scrollDismissesKeyboard(.interactively)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        stepView
                        if case .scanning = model.step { typeBarcode }
                    }
                        .padding()
                }
            }
        }
        .mealBar($track.meal)
        .openedFood($opened, model: track)
        // Owner: the label's photo buttons at the bottom, not inside the card at the top
        .safeAreaInset(edge: .bottom) {
            if let takeTitle = labelPhotoTitle {
                BottomButtons {
                    PhotoButtons(takeTitle: takeTitle, chooseTitle: "Choose a photo of the label") { jpeg in
                        Task { await model.readLabel(jpeg: jpeg) }
                    }
                }
            } else if let bar = resultBar {
                // 2026-12-01: real buttons at the bottom, not links under the results
                BottomButtons {
                    VStack(spacing: 10) {
                        switch bar {
                        case .createFirst:
                            createButton(prominent: true)
                            scanAgainButton(prominent: false)
                        case .scanFirst:
                            scanAgainButton(prominent: true)
                            createButton(prominent: false)
                        case .scanOnly:
                            scanAgainButton(prominent: true)
                        }
                    }
                }
            }
        }
        // Back to the camera (after a log, or Scan again): the typed barcode box starts empty for the next one
        .onChange(of: model.step) { _, step in if step == .scanning { typed = "" } }
        .navigationDestination(isPresented: Binding(get: { manual != nil }, set: { if !$0 { manual = nil } })) {
            if let manual {
                FoodEditorView(model: manual, onSaved: {}, onSavedFood: { model.savedManually($0) })
            }
        }
        // Pushed, not a sheet (R1). Logged or Scan again: the camera for the next barcode (SPEC-16); Back: the list
        .navigationDestination(item: $portionFood) { food in
            if let picking {
                PickAmountView(food: food) { picking.add($0) }
            } else {
                FoodPortionView(food: food, meal: track.meal, pushed: true, message: track.message, favorites: track,
                                again: PortionSheet.Again(title: "Scan again") { portionFood = nil; model.restart() }) { food, portion in
                    let ok = await track.log(food, portion: portion)
                    if ok { model.logged(food.name) }
                    return ok
                }
            }
        }
    }

    @ViewBuilder
    private var stepView: some View {
        switch model.step {
        case .scanning:
            if BarcodeScanner.isAvailable && !cameraFailed {
                BarcodeScanner(onCode: { code in
                    Haptics.scanned()
                    Task { await model.scanned(code, fromCamera: true) }
                }, onUnavailable: { cameraFailed = true })
                .frame(height: lists.scan ? 190 : 320) // bigger with no lists under it
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("Barcode camera")
            } else {
                Card {
                    Label("Camera isn't available — type the barcode instead", systemImage: "camera.metering.unknown")
                        .accessibilityIdentifier("cameraUnavailable")
                }
            }
        case .looking(let code):
            Card { HStack { ProgressView(); Text("Looking up \(code)…") } }
        case .found(let food), .saved(let food):
            // Owner: always a list first (even of one): tap the food for its amount, or + to log it now
            Card(title: model.code.map { "Barcode \($0)" }) {
                scannedRow(food, id: "scanned-\(food.name)") { openPortion(food) } quick: { await quickLog(food) }
            }
        case .custom(let food, let also):
            // The person's own food for this barcode first, then what the food sources found (2026-12-01)
            Card(title: "Your custom food") {
                scannedRow(food, id: "scanned-\(food.name)", custom: true) { openPortion(food) } quick: { await quickLog(food) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("customFoodSection")
            if !also.isEmpty {
                Card(title: "Also found") {
                    ForEach(also, id: \.ref) { other in
                        scannedRow(other, id: "also-\(other.name)") { openPortion(other) } quick: { await quickLog(other) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("alsoFoundSection")
            }
        case .choose(let foods, let code):
            Card(title: "Which one is it?") {
                Text("The sources don't agree on barcode \(code). Pick the right one:")
                    .font(.subheadline)
                    .foregroundStyle(palette.color("subtle"))
                ForEach(foods, id: \.id) { food in
                    scannedRow(food, id: "choice-\(food.name)") {
                        openPortion(food) // straight away; remembering the pick for the barcode follows
                        Task { await model.pick(food) }
                    } quick: {
                        await model.pick(food)
                        return await quickLog(food)
                    }
                }
            }
        case .notFound(let code):
            Card(title: "Barcode \(code)") {
                Text("We don't know this barcode yet").font(.headline).accessibilityIdentifier("unknownBarcode")
                Text("We checked My foods, Open Food Facts, FatSecret and USDA. Make it a custom food and it comes up first the next time you scan it.")
                    .font(.subheadline)
                    .foregroundStyle(palette.color("subtle"))
            }
        case .readingLabel:
            Card { HStack { ProgressView(); Text("Reading the label…") } }
        case .review, .creating:
            EmptyView() // shown full-size above
        case .saving:
            Card { HStack { ProgressView(); Text("Saving…") } }
        case .failed(let message):
            Card {
                Text(message).accessibilityIdentifier("scanMessage")
                Button("Start over") { model.restart() }
            }
        }
    }

    /// When the label can be photographed (an unknown barcode, or a label that didn't read): the camera button's title.
    private var labelPhotoTitle: String? {
        switch model.step {
        case .failed(let message) where model.code != nil && message == ScanModel.unreadable: return "Try the label again"
        default: return nil
        }
    }

    private var typeBarcode: some View {
        HStack {
            TextField("Type a barcode", text: $typed)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("barcodeField")
            Button("Look up") {
                Task { await model.scanned(typed) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(typed.filter(\.isNumber).count < 6)
            .accessibilityIdentifier("lookUpBarcode")
        }
    }

    /// Which buttons sit at the bottom of a result (nil: none). Nothing found: Create custom food comes first.
    private enum ResultBar { case createFirst, scanFirst, scanOnly }

    /// The buttons under a result. The server keeps one food of yours per barcode, so with yours already there
    /// (your custom food, or one just saved) there's no Create custom food: it could only fail at the end.
    private var resultBar: ResultBar? {
        switch model.step {
        case .found, .choose: return .scanFirst
        case .custom, .saved: return .scanOnly
        case .notFound: return .createFirst
        default: return nil
        }
    }

    private func scanAgainButton(prominent: Bool) -> some View {
        BarButton(title: "Scan again", systemImage: "barcode.viewfinder", prominent: prominent) { model.restart() }
            .accessibilityIdentifier("scanAgain")
    }

    private func createButton(prominent: Bool) -> some View {
        BarButton(title: prominent ? "Create custom food" : "Not right? Create custom food", systemImage: prominent ? "plus" : nil, prominent: prominent) { model.startCustom() }
            .accessibilityIdentifier("createCustomFood")
    }

    /// A found food's row: tap it for the amount; + logs it now (its last amount, or one serving).
    private func scannedRow(_ food: Food, id: String, custom: Bool = false, open: @escaping () -> Void, quick: @escaping () async -> Bool) -> some View {
        HStack {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    FoodRow(food: food)
                    if custom { CustomFoodTag() }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canOpen(food))
            .accessibilityIdentifier(id)
            if food.isLoggable && picking == nil {
                QuickAddButton(name: food.name) {
                    guard await quick() else { return false }
                    Haptics.added(meal: track.meal)
                    return true
                }
            }
        }
    }

    /// The + : logged as the search's + logs it, then back to the camera for the next barcode (SPEC-16).
    private func quickLog(_ food: Food) async -> Bool {
        let ok = await track.quickLog(food)
        if ok { model.logged(food.name) }
        return ok
    }

    /// Can be opened: logged, or (Add ingredient) put in the recipe.
    private func canOpen(_ food: Food) -> Bool { picking.map { $0.canUse(food) } ?? food.isLoggable }

    private func openPortion(_ food: Food) {
        guard canOpen(food) else { return }
        if let picking, food.isQuickMeal {
            Task { await picking.addMeal(food) }
            return
        }
        portionFood = food
    }
}
