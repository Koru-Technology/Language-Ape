import SwiftData
import SwiftUI

/// Sheet for fixing a story's pages after import: reorder, delete, and correct OCR text.
/// The rules (reindexing, trimming) live in `Story`'s page-editing methods.
struct PageEditorView: View {
    let story: Story

    @Environment(\.dismiss) private var dismiss

    private var pages: [StoryPage] { story.sortedPages }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(pages.enumerated()), id: \.element.persistentModelID) { offset, page in
                        NavigationLink {
                            PageTextEditor(story: story, page: page, number: offset + 1)
                        } label: {
                            PageEditorRow(page: page, number: offset + 1)
                        }
                        .contextMenu {
                            if pages.count > 1 {
                                Button("Delete Page", systemImage: "trash", role: .destructive) {
                                    story.deletePage(page)
                                }
                            }
                        }
                        .deleteDisabled(pages.count <= 1)
                    }
                    .onMove { story.movePages(fromOffsets: $0, toOffset: $1) }
                    .onDelete { offsets in
                        guard pages.count > 1 else { return }
                        offsets.map { pages[$0] }.forEach(story.deletePage)
                    }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle("Edit Pages")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closePageEditor")
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }

    private var footer: String {
        #if os(iOS)
        "Tap a page to fix its text. Tap Edit to reorder or delete pages. A story keeps at least one page."
        #else
        "Click a page to fix its text. Drag pages to reorder them. A story keeps at least one page."
        #endif
    }
}

private struct PageEditorRow: View {
    let page: StoryPage
    let number: Int

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let data = page.imageData, let image = Image(data: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48)
                    .frame(maxHeight: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Page \(number)")
                    .font(.headline)
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var preview: String {
        let text = page.text.replacingOccurrences(of: "\n", with: " ")
        return text.isEmpty ? "No text" : text
    }
}

/// Edits one page's text. Changes apply only on Save.
private struct PageTextEditor: View {
    let story: Story
    let page: StoryPage
    let number: Int

    @Environment(\.dismiss) private var dismiss
    @State private var draft: String

    init(story: Story, page: StoryPage, number: Int) {
        self.story = story
        self.page = page
        self.number = number
        _draft = State(initialValue: page.text)
    }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(minHeight: 240)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Page \(number) text")
                    .accessibilityIdentifier("pageTextEditor")
            } footer: {
                Text("Separate paragraphs with a blank line.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Page \(number)")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    story.updateText(of: page, to: draft)
                    dismiss()
                }
                .disabled(draft == page.text)
            }
        }
    }
}

/// Self-contained reader toolbar button that presents `PageEditorView`.
struct EditPagesButton: View {
    let story: Story
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            Label("Edit Pages", systemImage: "doc.text.magnifyingglass")
        }
        .disabled(story.pages.isEmpty)
        .sheet(isPresented: $isPresented) {
            PageEditorView(story: story)
        }
    }
}
