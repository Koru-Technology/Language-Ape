#if os(iOS)
import SwiftUI
import UIKit

/// Long-press-then-drag selection for iOS, backed by `UILongPressGestureRecognizer`.
///
/// A SwiftUI `DragGesture` inside a `ScrollView` blocks the scroll view from scrolling, even when
/// attached as a simultaneous gesture. A UIKit long press only begins after the finger has stayed
/// still for `minimumPressDuration`, so swipes still scroll; once it begins, it keeps reporting
/// movement until the finger lifts.
struct LongPressDragRecognizer<Space: CoordinateSpaceProtocol>: UIGestureRecognizerRepresentable {
    var coordinateSpace: Space
    var minimumDuration: TimeInterval = 0.3
    var onChanged: (_ start: CGPoint, _ location: CGPoint) -> Void
    var onEnded: () -> Void

    final class Coordinator {
        var start: CGPoint?
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = minimumDuration
        recognizer.allowableMovement = 10
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let location = context.converter.location(in: coordinateSpace)
        switch recognizer.state {
        case .began:
            context.coordinator.start = location
            UISelectionFeedbackGenerator().selectionChanged()
            onChanged(location, location)
        case .changed:
            onChanged(context.coordinator.start ?? location, location)
        case .ended, .cancelled, .failed:
            if context.coordinator.start != nil { onEnded() }
            context.coordinator.start = nil
        default:
            break
        }
    }
}
#endif
