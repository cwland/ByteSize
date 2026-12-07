import ByteSizeKit
import SwiftUI

/// Photo: a barcode → its food; a nutrition label → check it, save it, log it; a plate of food → the AI's list.
struct PhotoSheet: View {
    @Bindable var model: EstimateModel
    let track: TrackFoodModel
    let units: Units
    /// After logging: the (+) menu's sheet closes; inside Track Food it goes back to the search.
    let onLogged: (String) -> Void
    @State private var draft: AiDraft?
    @State private var read: AiDraft? // what the AI read, so values corrected on review aren't marked AI
    @State private var notHere: String?
    @State private var portionFood: Food?
    @State private var reading = false
    @State private var opened: OpenedFood?
    @State private var editing: EstimatePick?
    /// Read the label again: the note, and a count that gives the review a fresh start with each new reading.
    @State private var labelNote = ""
    @State private var labelReads = 0
    @Environment(\.palette) private var palette

    var body: some View {
        Form {
            if let draft {
                LabelReview(draft: draft) { edited in
                    if let food = await model.save(edited, original: read) {
                        self.draft = nil
                        openPortion(food)
                    }
                }
                .id(labelReads)
                // 2026-12-01: the AI read it wrong — the same photo again, with a note
                RetryNoteSection(note: $labelNote, title: "Read the label again", busy: model.busy) {
                    if let again = await model.readLabelAgain(note: labelNote) {
                        self.draft = again // not the unwrapped copy above
                        read = again
                        labelNote = ""
                        labelReads += 1
                    }
                }
            } else if !model.items.isEmpty {
                if let sent = model.sentNote {
                    Section { Text("Your note: “\(sent)”").font(.subheadline).foregroundStyle(palette.color("subtle")).accessibilityIdentifier("sentNote") }
                }
                if let note = model.assumedNote {
                    // a whole package read as 1 serving: worth a look before logging
                    Section { Label(note, systemImage: "exclamationmark.triangle").accessibilityIdentifier("checkAmount") }
                }
                EstimateItemsView(model: model, editing: $editing, onLogged: onLogged)
                // 2026-12-01: the AI got it wrong — the same photo again, with a note
                RetryNoteSection(note: $model.retryNote, title: "Try again with this photo", busy: model.busy,
                                 footer: "The same photo is read again with your note. Amounts you changed start over.") {
                    _ = await model.retryWithNote()
                }
                Section {
                    // R1: the AI got it wrong — the photo choices again
                    Button("Retake photo", systemImage: "camera.rotate") { model.clearItems() }
                        .disabled(model.busy) // not while Try again is reading
                        .accessibilityIdentifier("retakePhoto")
                }
            } else {
                Section {
                    Text("A barcode, a Nutrition Facts label or a plate of food.")
                        .foregroundStyle(palette.color("subtle"))
                }
                // 2026-12-01: what it is, to guide the AI (sent with the photo)
                Section {
                    TextField("Like “Chipotle chicken bowl, no rice”", text: $model.photoNote, axis: .vertical)
                        .lineLimit(2...4)
                        .accessibilityIdentifier("photoNote")
                } header: {
                    Text("What is it? (optional)")
                } footer: {
                    Text("The AI reads this along with the photo. Leave it empty if the photo says it all.")
                }
                if reading {
                    Section { HStack { ProgressView(); Text("Reading the photo…") } }
                } else {
                    FoodLists(model: track, units: units, opened: $opened)
                }
            }
            if let message = notHere ?? model.message {
                Section { Text(message).foregroundStyle(palette.color("error")).accessibilityIdentifier("photoMessage") }
            }
        }
        .keyboardDone() // a way to put the keyboard away (2026-12-01)
        // Owner: Take photo / Choose photo at the bottom, not at the top of the list
        .safeAreaInset(edge: .bottom) {
            if draft == nil && model.items.isEmpty && !reading {
                BottomButtons { PhotoButtons { jpeg in read(jpeg) } }
            }
        }
        .mealBar($model.meal)
        // One meal for this screen and its lists
        .onChange(of: model.meal) { track.meal = model.meal }
        .onChange(of: track.meal) { model.meal = track.meal }
        .openedFood($opened, model: track)
        .scrollDismissesKeyboard(.interactively)
        .estimateAmount($editing, model: model)
        // Pushed, not a sheet (R1): a sheet over this one could close both
        .navigationDestination(item: $portionFood) { food in
            FoodPortionView(food: food, meal: model.meal, pushed: true, message: track.message, favorites: track,
                            again: PortionSheet.Again(title: "Take another photo") { portionFood = nil }) { food, portion in
                let ok = await track.log(food, portion: portion)
                if ok { onLogged(food.name) }
                return ok
            }
        }
    }

    private func read(_ jpeg: Data) {
        reading = true
        Task {
            switch await model.photo(jpeg: jpeg) {
            case .food(let food): openPortion(food)
            case .draft(let d):
                draft = d
                read = d
            case .items, .nothing: break
            }
            reading = false
        }
    }

    private func openPortion(_ food: Food) {
        guard food.isLoggable else {
            notHere = "\(food.name): log quick meals from My Foods"
            return
        }
        portionFood = food
    }
}
