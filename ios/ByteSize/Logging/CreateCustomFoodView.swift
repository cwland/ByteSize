import ByteSizeKit
import SwiftUI

/// Create custom food (2026-12-01): a name, a brand and the scanned barcode (linked, so the next scan finds this
/// food first), then the nutrition from a label photo (the AI reads it) or typed in by hand.
struct CreateCustomFoodView: View {
    @Bindable var model: ScanModel
    let code: String
    let enterManually: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $model.customName).accessibilityIdentifier("customName")
                TextField("Brand (optional)", text: $model.customBrand)
                LabeledContent("Barcode") {
                    HStack(spacing: 6) {
                        Text(code).monospacedDigit()
                        Image(systemName: "link").foregroundStyle(palette.color("primary")).accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("customBarcode")
            } footer: {
                Text("Scanning this barcode will find this food first.")
            }
            Section("Add the nutrition") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Scan the nutrition label", systemImage: "camera").font(.headline)
                    Text("AI reads the label and fills everything in. You check it before saving.")
                        .font(.subheadline)
                        .foregroundStyle(palette.color("subtle"))
                    PhotoButtons(takeTitle: "Take a photo of the label", chooseTitle: "Choose a photo of the label") { jpeg in
                        Task { await model.readLabel(jpeg: jpeg) }
                    }
                    .accessibilityIdentifier("scanLabelOption")
                }
                .padding(.vertical, 4)
                Button(action: enterManually) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Enter it myself", systemImage: "pencil").font(.headline)
                        Text("Type the serving size, calories and macros.")
                            .font(.subheadline)
                            .foregroundStyle(palette.color("subtle"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("enterManuallyOption")
            }
            Section {
                Button("Scan again") { model.restart() }.accessibilityIdentifier("scanAgain")
            }
        }
        .keyboardDone()
    }
}
