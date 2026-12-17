import SwiftUI

/// What can be open over the window.
enum Panel: Equatable {
    case news(Reading)
    /// A game's achievements, opened at one of them or at the top.
    case achievements(game: Int, name: String, at: String?)
    case update(Update)
}

extension AppModel {
    func open(_ panel: Panel) { withAnimation(.easeOut(duration: 0.18)) { self.panel = panel } }
    func closePanel() { withAnimation(.easeOut(duration: 0.18)) { panel = nil } }
}

/// The frame around one: dims the window, stays inside it whatever its size, and closes with Done, Esc or a click outside.
struct PanelFrame<Content: View, Buttons: View>: View {
    @Environment(AppModel.self) private var model
    var height: CGFloat = 820
    @ViewBuilder let content: Content
    /// At the bottom left, across from Done.
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { model.closePanel() }.accessibilityHidden(true)
            VStack(spacing: 0) {
                content.frame(maxHeight: .infinity)
                Theme.line.frame(height: 1)
                HStack(spacing: 10) {
                    buttons
                    Spacer()
                    Button("Done") { model.closePanel() }.buttonStyle(SolidButton()).keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
            .frame(maxWidth: 700, maxHeight: height)
            .background(Color(white: 0.085))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
            .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }
}

struct PanelView: View {
    let panel: Panel

    var body: some View {
        switch panel {
        case .news(let reading): NewsPanel(reading: reading)
        case .achievements(let game, let name, let id): AchievementsPanel(game: game, name: name, start: id)
        case .update(let update): UpdatePanel(update: update)
        }
    }
}
