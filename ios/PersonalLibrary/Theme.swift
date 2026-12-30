import SwiftUI

/// Black, like Apple TV on an iPhone. The colour on screen comes from the films.
enum Theme {
    static let canvas = Color.black
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let raised = Color(white: 0.12)
    static let hairline = Color.white.opacity(0.12)
    static let gutter: CGFloat = 20
    static let cardRadius: CGFloat = 14
    static let card = CGSize(width: 268, height: 186)
}

struct ProgressLine: View {
    let fraction: Double
    var body: some View {
        Capsule().fill(.white.opacity(0.28))
            .overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(Color.white).frame(width: max($0.size.width * fraction, 4)) }
            }
            .frame(height: 4)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// White, like the play button on a television. The one loud control on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 24)
            .frame(height: 48)
            .background(Color(white: 0.96), in: .capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(.capsule)
    }
}
