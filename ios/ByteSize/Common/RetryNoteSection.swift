import SwiftUI

/// "Not right? Tell the AI what it is" (2026-12-01): a note, and a button that reads the same photo again with it.
/// Sections only: put it in a Form.
struct RetryNoteSection: View {
    @Binding var note: String
    let title: String
    let busy: Bool
    var footer: String?
    let retry: () async -> Void

    var body: some View {
        Section {
            TextField("Like “there's also fajita veggies”", text: $note, axis: .vertical)
                .lineLimit(1...3)
                .disabled(busy)
                .accessibilityIdentifier("retryNote")
            Button {
                KeyboardCloser.closeNow() // the new reading replaces the list
                Task { await retry() }
            } label: {
                HStack { Spacer(); if busy { ProgressView() } else { Label(title, systemImage: "arrow.clockwise").bold() }; Spacer() }
            }
            .disabled(busy || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("retryWithNote")
        } header: {
            Text("Not right? Tell the AI what it is")
        } footer: {
            if let footer { Text(footer) }
        }
    }
}
