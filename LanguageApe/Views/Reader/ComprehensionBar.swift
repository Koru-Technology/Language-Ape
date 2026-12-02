import SwiftUI

/// A thin bar under the page: "N% Comprehension" with a slim progress line. N is the share of the
/// page's words that are NOT on the study list (`ReaderModel.comprehension`).
struct ComprehensionBar: View {
    let fraction: Double
    let theme: ReaderTheme

    private var percent: String { ReaderModel.percentText(fraction) }

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: min(max(fraction, 0), 1))
                .progressViewStyle(.linear)
                .tint(theme.secondaryTextColor)
                .frame(maxWidth: 160)
            Text("\(percent) Comprehension")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(theme.secondaryTextColor)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(theme.pageBackground)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(percent) comprehension")
        .accessibilityValue(percent)
        .accessibilityIdentifier("comprehensionBar")
    }
}
