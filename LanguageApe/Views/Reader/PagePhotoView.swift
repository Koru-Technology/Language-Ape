import SwiftUI

/// The original photo of a page, fitted to the available width. Pinch to zoom (or double-tap /
/// double-click to toggle 2×), then scroll around the enlarged photo.
struct PagePhotoView: View {
    let imageData: Data
    let pageNumber: Int

    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                if let image = Image(data: imageData) {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: max(geometry.size.width - 24, 1) * ReaderLayout.clampZoom(zoom * pinch))
                        .padding(12)
                        .accessibilityLabel("Original photo of page \(pageNumber)")
                }
            }
            .defaultScrollAnchor(.top)
            .gesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in zoom = ReaderLayout.clampZoom(zoom * value.magnification) }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) { zoom = zoom > 1 ? 1 : 2 }
            }
        }
        .onChange(of: imageData) { zoom = 1 }
    }
}
