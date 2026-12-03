import SwiftUI

/// Settings › Anki. On the Mac: turn sync on, see how it went, and choose the deck and cards. On
/// iPhone and iPad it explains that the Mac does the syncing.
struct AnkiSettingsSection: View {
    var body: some View {
        #if os(macOS)
        MacAnkiSettings()
        #else
        Section {
            Text("To study your Study List in Anki, turn on Anki sync in Language Ape on your Mac. Words you save here reach Anki through iCloud, and words you've learned in Anki show as known here.")
                .foregroundStyle(.secondary)
        } header: {
            Text("Anki")
        }
        #endif
    }
}

#if os(macOS)
private struct MacAnkiSettings: View {
    @Environment(AnkiSync.self) private var ankiSync: AnkiSync?
    @AppStorage(AnkiSettings.Key.enabled) private var isEnabled = false
    @AppStorage(AnkiSettings.Key.deck) private var deck = AnkiSettings.defaultDeck
    @AppStorage(AnkiSettings.Key.productionCards) private var productionCards = false
    @AppStorage(AnkiSettings.Key.syncsWithAnkiWeb) private var syncsWithAnkiWeb = true
    @AppStorage(AnkiSettings.Key.address) private var address = AnkiConnectClient.defaultAddress
    @State private var apiKey = AnkiAPIKey.load() ?? ""

    var body: some View {
        Section {
            Toggle("Sync Study List with Anki", isOn: $isEnabled)
                .accessibilityIdentifier("ankiEnabled")
            if isEnabled, let ankiSync {
                LabeledContent("Status") {
                    Text(statusText(ankiSync.state))
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("ankiStatus")
                if case .needsConfirmation = ankiSync.state {
                    Button("Sync Anyway", role: .destructive) {
                        Task { await ankiSync.sync(confirmingDeletions: true) }
                    }
                }
                Button("Sync Now") { Task { await ankiSync.sync() } }
                    .disabled(ankiSync.isSyncing)
                    .accessibilityIdentifier("ankiSyncNow")
                TextField("Deck", text: $deck, prompt: Text(AnkiSettings.defaultDeck))
                Toggle("Also make English → Dutch cards", isOn: $productionCards)
                Toggle("Sync Anki with AnkiWeb", isOn: $syncsWithAnkiWeb)
                DisclosureGroup("AnkiConnect") {
                    TextField("Address", text: $address, prompt: Text(AnkiConnectClient.defaultAddress))
                    SecureField("API Key", text: $apiKey, prompt: Text("Optional"))
                        .onSubmit { AnkiAPIKey.save(apiKey) }
                        .onChange(of: apiKey) { _, key in AnkiAPIKey.save(key) }
                }
            }
        } header: {
            Text("Anki")
        } footer: {
            Text(footer)
        }
        .onChange(of: isEnabled) { _, enabled in
            if enabled { ankiSync?.schedule(after: .zero) }
        }
        .onChange(of: productionCards) { ankiSync?.schedule(after: .seconds(1)) }
    }

    private var footer: String {
        guard isEnabled else {
            return "Keeps your Study List and an Anki deck in step: saved words become cards, edits and deletions go both ways, and words you've learned in Anki count as known. Needs Anki open on this Mac with the AnkiConnect add-on (code 2055492159)."
        }
        return "Words you delete here are suspended in Anki and tagged \(AnkiNoteFormat.removedTag), so their review history stays. Turning off English → Dutch cards stops new ones; remove existing ones with Tools › Empty Cards in Anki. A new deck name applies to new cards."
    }

    private func statusText(_ state: AnkiSync.State) -> String {
        switch state {
        case .idle: "Not synced yet"
        case .syncing: "Syncing…"
        case .synced(let summary):
            summary.failures.isEmpty
                ? "Synced \(summary.date.formatted(date: .omitted, time: .shortened))"
                : "Synced, but \(summary.failures.count) word(s) failed: \(summary.failures.first ?? "")"
        case .needsConfirmation(let words, let notes):
            "This sync would delete \(words) word(s) here and remove \(notes) card(s) from Anki. Check that both are the libraries you expect, then sync anyway."
        case .failed(let error): error.message
        }
    }
}
#endif
