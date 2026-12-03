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

    /// Third-party code bundled with the app. Their licence texts are in the source, beside each file.
    static let components = [
        BundledComponent(
            name: "Readability.js",
            url: URL(string: "https://github.com/mozilla/readability")!,
            attribution: "Mozilla's Reader View library, used to find the article on a web page. © 2010 Arc90 Inc and Mozilla contributors.",
            version: "0.6.0",
            license: "Apache License 2.0",
            licenseURL: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!),
    ]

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

                Section {
                    ForEach(Self.components) { component in
                        ComponentRow(component: component)
                    }
                } header: {
                    Text("Open-Source Components")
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

/// A third-party library bundled with the app.
struct BundledComponent: Identifiable {
    let name: String
    let url: URL
    let attribution: String
    let version: String
    let license: String
    let licenseURL: URL
    var id: String { name }
}

private struct ComponentRow: View {
    let component: BundledComponent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Link(component.name, destination: component.url)
                .font(.headline)
            Text(component.attribution)
            Link(component.license, destination: component.licenseURL)
                .font(.subheadline)
            Text("Version \(component.version).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("creditsComponent")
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
