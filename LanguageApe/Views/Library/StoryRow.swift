import SwiftUI

/// One story in the library: thumbnail, title, preview, page count and date.
struct StoryRow: View {
    let story: Story

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail
                .frame(width: 48, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))

            VStack(alignment: .leading, spacing: 4) {
                Text(story.title.isEmpty ? "Untitled" : story.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(story.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(story.pages.count == 1 ? "1 page" : "\(story.pages.count) pages")
                    Text("·")
                    Text(story.lastOpenedAt ?? story.createdAt, style: .relative)
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var thumbnail: some View {
        if let data = story.sortedPages.first?.imageData, let image = Image(data: data) {
            image.resizable().scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(.background.secondary)
                Image(systemName: "doc.text")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
