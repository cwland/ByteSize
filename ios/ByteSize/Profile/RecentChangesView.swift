import ByteSizeKit
import SwiftUI

/// Profile › Recent changes: the web app's What's new list. The newest version is open; earlier ones open with a tap.
struct RecentChangesView: View {
    let model: RecentChangesModel
    @State private var opened: Set<String> = []
    @Environment(\.palette) private var palette

    var body: some View {
        List {
            Section {
                Text(model.versions)
                    .font(.subheadline)
                    .foregroundStyle(palette.color("subtle"))
                    .accessibilityIdentifier("changeVersions")
            }
            if let message = model.message {
                Section {
                    Text(message).foregroundStyle(palette.color("error"))
                    Button("Try again") { Task { await model.load() } }
                }
            } else if model.releases.isEmpty {
                Section { ProgressView() }
            }
            if let newest = model.releases.first {
                Section {
                    heading(newest, detail: day(newest)).accessibilityElement(children: .combine)
                    changes(newest)
                }
            }
            if model.releases.count > 1 {
                Section("Earlier updates") {
                    ForEach(model.releases.dropFirst()) { release in
                        row(release)
                        if opened.contains(release.id) { changes(release) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.color("page"))
        .navigationTitle("Recent changes")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func row(_ release: Release) -> some View {
        let open = opened.contains(release.id)
        return Button {
            withAnimation { opened.formSymmetricDifference([release.id]) }
        } label: {
            HStack {
                heading(release, detail: "\(day(release)) · \(release.count)")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(palette.color("subtle"))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier("release-\(release.version)")
    }

    private func heading(_ release: Release, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Version \(release.version)").font(.headline).foregroundStyle(palette.color("ink"))
            if let title = release.title { Text(title).font(.subheadline).foregroundStyle(palette.color("ink")) }
            Text(detail).font(.caption).foregroundStyle(palette.color("subtle"))
        }
    }

    private func changes(_ release: Release) -> some View {
        ForEach(release.groups) { group in
            VStack(alignment: .leading, spacing: 8) {
                Text(group.title).font(.subheadline.bold()).foregroundStyle(palette.color("subtle"))
                ForEach(group.changes, id: \.self) { change in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(change).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(palette.color("ink"))
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// "Dec 7, 2026"
    private func day(_ release: Release) -> String {
        guard let date = try? Date("\(release.date)T12:00:00Z", strategy: .iso8601) else { return release.date }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
