import SwiftUI

#if os(iOS)
import UIKit

/// Sets the window's light/dark appearance, crossfading the change.
///
/// SwiftUI's `preferredColorScheme` switches instantly, which flashes the wrong theme when the reader
/// opens or closes. Setting `overrideUserInterfaceStyle` inside a cross-dissolve transition fades the
/// whole window, title bar included, alongside the navigation animation. The first application
/// (at launch) isn't animated.
struct WindowColorScheme: UIViewRepresentable {
    var scheme: ColorScheme?
    var duration: TimeInterval = 0.35

    final class Coordinator {
        var hasApplied = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let style = Self.style(for: scheme)
        let coordinator = context.coordinator
        let duration = duration
        // The view may not be in a window yet during the first update.
        DispatchQueue.main.async {
            guard let window = view.window, window.overrideUserInterfaceStyle != style else { return }
            // A crossfade isn't motion, so it's fine with Reduce Motion on.
            if coordinator.hasApplied, duration > 0 {
                UIView.transition(with: window, duration: duration,
                                  options: [.transitionCrossDissolve, .allowAnimatedContent, .allowUserInteraction]) {
                    window.overrideUserInterfaceStyle = style
                }
            } else {
                window.overrideUserInterfaceStyle = style
            }
            coordinator.hasApplied = true
        }
    }

    nonisolated static func style(for scheme: ColorScheme?) -> UIUserInterfaceStyle {
        switch scheme {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
    }
}
#endif

extension View {
    /// The window's light/dark appearance: crossfaded on iOS, `preferredColorScheme` on macOS.
    func windowColorScheme(_ scheme: ColorScheme?) -> some View {
        #if os(iOS)
        background(WindowColorScheme(scheme: scheme))
        #else
        preferredColorScheme(scheme)
        #endif
    }
}
