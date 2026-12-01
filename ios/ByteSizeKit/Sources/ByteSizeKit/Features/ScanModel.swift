import Foundation
import Observation

/// Scan Food: a barcode is looked up; one nobody knows yet can have its nutrition label photographed and read by
/// the AI, then saved as the person's own food bound to that barcode (so the next scan finds it).
@MainActor
@Observable
public final class ScanModel {
    public enum Step: Equatable {
        case scanning
        case looking(String)
        case found(Food)
        /// The sources disagree on what the barcode is: pick one (remembered for it), or none of them.
        case choose([Food], code: String)
        /// The person's own food for the barcode, first, with what the sources found under it (2026-12-01).
        case custom(Food, also: [Food])
        /// Create custom food: name, brand and the barcode, then the label photo or typing it in.
        case creating(code: String)
        case notFound(String)
        case readingLabel
        case review(AiDraft, barcode: String)
        case saving
        case saved(Food)
        case failed(String)
    }

    public private(set) var step: Step = .scanning
    /// The barcode being worked on (kept through a failed label read, so it can be tried again).
    public private(set) var code: String?
    /// Why the last save didn't work (shown on the review form, edits kept).
    public private(set) var message: String?
    /// The food just logged; the camera is back for the next barcode (SPEC-16).
    public private(set) var lastLogged: String?
    /// Create custom food's name and brand; typed ones win over what the AI reads off the label.
    public var customName = ""
    public var customBrand = ""

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var lastRead: AiDraft?
    /// The label photo just read, for Read the label again (2026-12-01), and the note that read uses.
    @ObservationIgnored private var lastLabelPhoto: Data?
    @ObservationIgnored private var labelNote: String?
    /// The barcode just logged and when: the package is usually still in front of the camera.
    @ObservationIgnored private var justLogged: (code: String, at: Date)?
    @ObservationIgnored private let now: () -> Date
    /// How long the camera ignores the barcode just logged (a typed one always goes through).
    static let sameCodePause: TimeInterval = 3

    public static let unreadable = "Couldn't read that label. Try again with the whole Nutrition Facts panel in view."
    public static let needsPhotoAI = "Reading labels needs a photo AI service — set one up in the web app."

    public init(api: APIClient, now: @escaping () -> Date = Date.init) {
        self.api = api
        self.now = now
    }

    /// A code from the camera or typed. Ignored unless scanning (the camera reports the same code many times),
    /// and the camera's read of the product just logged is ignored for a moment.
    public func scanned(_ raw: String, fromCamera: Bool = false) async {
        guard step == .scanning else { return }
        let digits = raw.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return }
        if fromCamera, let last = justLogged, last.code == digits, now().timeIntervalSince(last.at) < Self.sameCodePause { return }
        code = digits
        step = .looking(digits)
        do {
            let hit = try await api.send(FoodAPI.barcode(digits))
            if hit.from == "mine", let food = hit.food {
                step = .custom(food, also: hit.alsoFound ?? [])
            } else if let choices = hit.choices, choices.count > 1 {
                code = hit.code
                step = .choose(choices, code: hit.code)
            } else {
                step = hit.food.map(Step.found) ?? .notFound(digits)
            }
        } catch {
            step = .failed(Self.text(error))
        }
    }

    /// The label photo for the barcode that wasn't found.
    public func readLabel(jpeg: Data) async {
        guard let code else { return }
        lastLabelPhoto = jpeg
        step = .readingLabel
        do {
            // The typed name and brand guide the AI on what it's reading (2026-12-01)
            let typed = [customName, customBrand].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let result = try await api.send(FoodAPI.analyzePhoto(jpeg: jpeg, mode: .label, note: labelNote ?? typed.joined(separator: ", ")))
            if var draft = result.draft {
                lastRead = draft
                let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                let brand = customBrand.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { draft.name = name }
                if !brand.isEmpty { draft.brand = brand }
                step = .review(draft, barcode: code)
            } else {
                step = .failed(result.labelReading ? Self.unreadable : Self.needsPhotoAI)
            }
        } catch APIError.server(503, _) {
            step = .failed(Self.needsPhotoAI)
        } catch {
            step = .failed(Self.text(error))
        }
    }

    /// Not right? The same label photo read again with the person's note.
    public func readLabelAgain(note: String) async {
        guard let jpeg = lastLabelPhoto else { return }
        let before = step
        labelNote = note
        defer { labelNote = nil }
        await readLabel(jpeg: jpeg)
        // A re-read that fails goes back to the review it had (and its edits), saying why
        if case .failed(let why) = step, case .review = before {
            step = before
            message = why
        }
    }

    /// Saves the (checked, maybe edited) label as the person's food with the barcode.
    public func save(_ draft: AiDraft) async {
        guard let code else { return }
        // What the AI read, so values the person corrected aren't marked AI
        let read = lastRead
        step = .saving
        message = nil
        do {
            let saved = try await api.send(FoodAPI.saveFood(draft, barcode: code, original: read))
            step = .saved(saved.food)
        } catch {
            // Back to the form with what they typed, to fix and save again
            message = Self.text(error)
            step = .review(draft, barcode: code)
        }
    }

    /// Save the checked label and add it to the meal (`add`, the log): back to the camera once both worked.
    public func saveAndAdd(_ draft: AiDraft, add: (Food) async -> Bool) async -> Bool {
        await save(draft)
        guard case .saved(let food) = step else { return false }
        guard await add(food) else { return false }
        logged(food.name)
        return true
    }

    /// Create custom food, from a barcode nobody knows or a match that isn't the right product.
    public func startCustom() {
        guard let code else { return }
        customName = ""
        customBrand = ""
        message = nil
        step = .creating(code: code)
    }

    /// "Enter it myself": a new food with the barcode and the typed name and brand filled in.
    public func foodEditor() -> FoodEditorModel {
        let editor = FoodEditorModel(api: api, food: nil)
        editor.barcode = code ?? ""
        editor.name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        editor.brand = customBrand.trimmingCharacters(in: .whitespacesAndNewlines)
        return editor
    }

    /// Typed in by hand (the food editor, with the barcode): saved like a label would be.
    public func savedManually(_ food: Food) {
        step = .saved(food)
    }

    /// A scanned food was logged: back to the camera for the next one.
    public func logged(_ name: String) {
        justLogged = code.map { ($0, now()) }
        restart()
        lastLogged = name
    }

    /// The product picked from the list: opened, and remembered for the barcode (a failure to remember doesn't stop it).
    public func pick(_ food: Food) async {
        guard case .choose(_, let code) = step else { return }
        step = .found(food)
        _ = try? await api.send(FoodAPI.pickBarcode(code, foodId: food.id))
    }

    /// None of the listed products: photograph the label instead (saved as the person's food, which wins next time).
    public func noneOfThese() {
        guard case .choose(_, let code) = step else { return }
        step = .notFound(code)
    }

    public func restart() {
        lastRead = nil
        step = .scanning
        code = nil
        message = nil
    }

    private static func text(_ error: Error) -> String {
        (error as? APIError)?.message ?? error.localizedDescription
    }
}
