import SwiftUI

/// Acknowledgements: the app's licence and source, and every data source of the Dutch lexicon
/// with its licence and attribution (required by CC BY-SA 4.0).
struct CreditsView: View {
    var lexicon: any Lexicon = LexiconStore.shared
    /// Shown in a sheet (iOS, iPadOS) with a Done button, or in its own window (Mac).
    var showsDoneButton = true

    @Environment(\.dismiss) private var dismiss

    /// The Mac's Acknowledgements window (App menu › Acknowledgements).
    static let windowID = "acknowledgements"
    static let repositoryURL = URL(string: "https://github.com/Koru-Technology/Language-Ape")!
    static let agplURL = URL(string: "https://www.gnu.org/licenses/agpl-3.0.html")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Language Ape is free software under the GNU Affero General Public License v3.0. Its source code, the Dutch dictionary database and the script that builds it are published on GitHub.")
                    Link("Source Code on GitHub", destination: Self.repositoryURL)
                    Link("GNU AGPL v3.0", destination: Self.agplURL)
                } header: {
                    Text("Language Ape")
                }

                Section {
                    if lexicon.sources.isEmpty {
                        Text("This build doesn't include the dictionary database.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(lexicon.sources) { source in
                        SourceRow(source: source)
                    }
                } header: {
                    Text("Dutch Dictionary Data")
                } footer: {
                    Text("The dictionary database is a separate work licensed under CC BY-SA 4.0. It was adapted from the sources above.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Acknowledgements")
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}

private struct SourceRow: View {
    let source: LexiconSource

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let url = source.url {
                Link(source.name, destination: url)
                    .font(.headline)
            } else {
                Text(source.name).font(.headline)
            }
            Text(source.attribution)
            Group {
                if let licenseURL = source.licenseURL {
                    Link(source.license, destination: licenseURL)
                } else {
                    Text(source.license)
                }
            }
            .font(.subheadline)
            Text("Version \(source.version). \(source.modificationNote)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("creditsSource")
    }
}
