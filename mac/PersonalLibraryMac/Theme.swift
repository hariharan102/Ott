import SwiftUI

/// One neutral graphite ramp. The colour on screen comes from the films.
enum Theme {
    static let canvas = Color(red: 0.153, green: 0.153, blue: 0.153)
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let raised = Color(red: 0.212, green: 0.212, blue: 0.216)
    static let hairline = Color.white.opacity(0.09)
    
    static let gutter: CGFloat = 40
    static let cardRadius: CGFloat = 12
    static let card = CGSize(width: 275, height: 185)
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
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 28)
            .frame(height: 36)
            .background(Color(white: hovering ? 1 : 0.94), in: .capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(.capsule)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
