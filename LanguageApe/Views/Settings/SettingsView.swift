import SwiftUI

/// App settings: the default reading theme, font and text size. A story can override theme and
/// font from the reader's Appearance menu or the library's context menu.
struct SettingsView: View {
    var showsDoneButton = false

    @Environment(\.dismiss) private var dismiss
    @AppStorage(ReaderAppearance.Key.theme) private var theme = ReaderAppearance.defaultTheme.rawValue
    @AppStorage(ReaderAppearance.Key.font) private var font = ReaderAppearance.defaultFont.rawValue
    @AppStorage(ReaderAppearance.Key.fontSize) private var fontSize = ReaderView.defaultFontSize
    @AppStorage(PopoverRevealMode.key) private var revealMode = PopoverRevealMode.default.rawValue
    @AppStorage(KnownWords.thresholdKey) private var knownThreshold = KnownWords.defaultThreshold

    private var appearance: ReaderAppearance {
        ReaderAppearance.resolve(globalTheme: theme, globalFont: font, storyTheme: nil, storyFont: nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Theme", selection: $theme) {
                        ForEach(ReaderTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme.rawValue)
                        }
                    }
                    .accessibilityIdentifier("themePicker")
                    Picker("Font", selection: $font) {
                        ForEach(ReaderFont.available) { font in
                            Text(font.displayName)
                                .font(font.font(size: 17))
                                .tag(font.rawValue)
                        }
                    }
                    .accessibilityIdentifier("fontPicker")
                    LabeledContent("Text Size") {
                        Stepper("\(Int(fontSize)) pt", value: $fontSize, in: 14...40, step: 2)
                            .fixedSize()
                    }
                } header: {
                    Text("Reading")
                } footer: {
                    Text("These are the defaults for every story. To change one story, use Appearance in the reader or the story's menu in the Library.")
                }

                Section {
                    Picker("When I tap a word", selection: $revealMode) {
                        ForEach(PopoverRevealMode.allCases) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                    .accessibilityIdentifier("revealModePicker")
                } header: {
                    Text("Tapping a Word")
                } footer: {
                    Text("Hiding the translation lets you try to recall the meaning first. Tap the book to see it, or the star to add the word to your study list.")
                }

                Section {
                    LabeledContent("Known After") {
                        Stepper("\(knownThreshold) days", value: $knownThreshold, in: KnownWords.thresholdRange)
                            .fixedSize()
                    }
                    .accessibilityIdentifier("knownThreshold")
                } header: {
                    Text("Study List")
                } footer: {
                    Text("A word counts as known once Anki schedules it this many days apart. Known words aren't highlighted while reading. You can also mark a word as known yourself in the Study List.")
                }

                AnkiSettingsSection()

                Section("Preview") {
                    preview
                }

                Section {
                    LabeledContent("iCloud Sync") {
                        Text(syncStatusText)
                    }
                    .accessibilityIdentifier("iCloudStatus")
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Stories, your study list and these settings sync between your devices through your own iCloud account. Text size and page photos stay on each device.")
                }
            }
            .task { syncStatus = await CloudSync.status() }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    private var preview: some View {
        Text("Op zondag fietsen Pieter en zijn zus naar het strand. Het waait hard, maar de zon schijnt.")
            .font(appearance.font.font(size: fontSize))
            .foregroundStyle(appearance.theme.textColor)
            .lineSpacing(fontSize * 0.45)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appearance.theme.pageBackground, in: RoundedRectangle(cornerRadius: 12))
            .environment(\.colorScheme, appearance.theme.colorScheme ?? systemScheme)
            .accessibilityIdentifier("appearancePreview")
    }

    @Environment(\.colorScheme) private var systemScheme
    @State private var syncStatus = CloudSync.Status.checking

    private var syncStatusText: String {
        switch syncStatus {
        case .unavailable: "Not available in this build"
        case .checking: "Checking…"
        case .syncing: "On"
        case .signedOut: "Sign in to iCloud to sync"
        case .restricted: "Restricted on this device"
        case .error(let message): message
        }
    }
}
