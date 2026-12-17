import SwiftUI

enum Theme {
    static let background = Color(red: 0.039, green: 0.039, blue: 0.043)
    static let raised = Color.white.opacity(0.06)
    static let line = Color.white.opacity(0.08)
    static let dim = Color.white.opacity(0.5)
    static let faint = Color.white.opacity(0.3)
    static let live = Color(red: 0.45, green: 0.95, blue: 0.6)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// The one prominent action on a screen.
struct SolidButton: ButtonStyle {
    var accent = GameAccent.plain
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(accent.text)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(accent.fill.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Secondary actions.
struct QuietButton: ButtonStyle {
    /// Matches SolidButton's size, for sitting beside one.
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: large ? .semibold : .medium))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, large ? 18 : 12).padding(.vertical, large ? 9 : 6)
            .background(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08), in: Capsule())
    }
}

/// A switch with a title and a line explaining what it does.
struct SettingToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch).controlSize(.small)
    }
}
