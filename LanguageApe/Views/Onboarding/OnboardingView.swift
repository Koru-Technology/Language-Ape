import SwiftUI

/// One screen of the first-run tips. Pure data, so the copy for each platform is unit-tested.
nonisolated enum OnboardingStep: Int, CaseIterable, Identifiable {
    case tap, drag, save

    var id: Int { rawValue }

    enum Platform { case touch, pointer }

    static var currentPlatform: Platform {
        #if os(iOS)
        .touch
        #else
        .pointer
        #endif
    }

    var systemImage: String {
        switch self {
        case .tap: "hand.tap"
        case .drag: "hand.draw"
        case .save: "star"
        }
    }

    func title(for platform: Platform = currentPlatform) -> String {
        switch (self, platform) {
        case (.tap, .touch): "Tap a word"
        case (.tap, .pointer): "Click a word"
        case (.drag, _): "Select a phrase"
        case (.save, _): "Save what you want to remember"
        }
    }

    func message(for platform: Platform = currentPlatform) -> String {
        switch (self, platform) {
        case (.tap, .touch): "Tap any word on the page to see its translation right above it."
        case (.tap, .pointer): "Click any word on the page to see its translation right above it."
        case (.drag, .touch): "Touch and hold a word, then drag across the words you want. Let go to translate the whole phrase."
        case (.drag, .pointer): "Click and drag across several words. Let go to translate the whole phrase."
        case (.save, _): "Tap the star to add a word or phrase to your study list. Words on your study list are highlighted in yellow wherever they appear."
        }
    }

    var isLast: Bool { self == Self.allCases.last }
}

/// First-run tips, shown once after the Dutch pack is installed (see `AppState.shouldShowOnboarding`).
struct OnboardingView: View {
    let onFinish: () -> Void

    @State private var step: OnboardingStep = .tap

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: step.systemImage)
                        .font(.largeTitle)
                        .imageScale(.large)
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 40)
                        .accessibilityHidden(true)
                    Text(step.title())
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(step.message())
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .id(step)

            VStack(spacing: 16) {
                pageIndicator
                HStack {
                    if step.isLast {
                        Spacer()
                    } else {
                        Button("Skip", action: onFinish)
                        Spacer()
                    }
                    Button(step.isLast ? "Get Started" : "Next") {
                        if let next = OnboardingStep(rawValue: step.rawValue + 1) {
                            step = next
                        } else {
                            onFinish()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
        }
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 360, idealHeight: 400)
        #endif
    }

    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases) { item in
                Circle()
                    .fill(item == step ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tip \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
    }
}
