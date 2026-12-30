import SwiftUI

/// The iPhone's own colours, light and dark, and one red. Everything else on screen comes from the covers.
enum Theme {
    static let canvas = Color(.systemBackground)
    static let raised = Color(.secondarySystemBackground)
    static let field = Color(.tertiarySystemFill)
    static let ink = Color.primary
    static let quiet = Color.secondary
    static let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.22, blue: 0.33, alpha: 1) : UIColor(red: 0.92, green: 0.10, blue: 0.22, alpha: 1) })
    static let hairline = Color(.separator)
    /// For songs that come without a cover.
    static let sleeves: [Color] = [
        Color(red: 0.42, green: 0.17, blue: 0.18), Color(red: 0.18, green: 0.29, blue: 0.24), Color(red: 0.60, green: 0.42, blue: 0.16),
        Color(red: 0.17, green: 0.17, blue: 0.31), Color(red: 0.58, green: 0.33, blue: 0.22), Color(red: 0.25, green: 0.30, blue: 0.36),
    ]
    static let gutter: CGFloat = 20
}

extension View {
    /// A cover's small corners, and the fine line that keeps a pale one off a pale page.
    func sleeve(_ radius: CGFloat = 8) -> some View {
        clipShape(.rect(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) }
    }
}

/// Play and Shuffle: red words on a quiet ground.
struct WideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity).frame(height: 48).background(Theme.field, in: .capsule)
            .opacity(configuration.isPressed ? 0.6 : 1).contentShape(.capsule)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 24).frame(height: 50).background(Theme.accent, in: .capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35).contentShape(.capsule)
    }
}

/// Dims a little under the finger, as covers do in Apple's apps.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).contentShape(.rect)
    }
}

struct Blank<Extra: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var extra: Extra
    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 22, weight: .bold))
            Text(detail).font(.system(size: 17)).foregroundStyle(Theme.quiet)
            extra
        }
        .multilineTextAlignment(.center).padding(32)
    }
}
extension Blank where Extra == EmptyView { init(title: String, detail: String) { self.init(title: title, detail: detail) {} } }
