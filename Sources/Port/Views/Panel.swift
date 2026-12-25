import SwiftUI

/// What can be open over the window.
enum Panel: Equatable {
    case news(Reading)
    /// A game's achievements, opened at one of them or at the top.
    case achievements(game: Int, name: String, at: String?)
    case update(Update)
    /// What a game asks its player to accept before it starts.
    case agreements(game: Int, name: String, list: [Agreement])
    /// Which of a game's two saves to keep, asked for Steam.
    case saveConflict(SaveConflict)
    case mods(Game)
    /// What went wrong in a game, for its player to pass on.
    case report(Game, ProblemReport.Problem?)
    /// A game's saves couldn't be synced, asked for Steam.
    case syncFailed(game: Int, name: String)
    /// Someone on the friends list.
    case friend(Friend)
}

extension AppModel {
    func open(_ panel: Panel) { withAnimation(.easeOut(duration: 0.18)) { self.panel = panel } }
    func closePanel() { withAnimation(.easeOut(duration: 0.18)) { panel = nil } }
}

/// The frame around one: dims the window, stays inside it whatever its size, and closes with Done, Esc or a click outside.
struct PanelFrame<Content: View, Buttons: View>: View {
    @Environment(AppModel.self) private var model
    var height: CGFloat = 820
    var width: CGFloat = 700
    /// What the button that closes it says, when there is something else to choose. Alone, it is Done and the main button.
    var close: String?
    /// The main button, in the corner, where Done otherwise is.
    var main: AnyView?
    @ViewBuilder let content: Content
    /// At the bottom left, across from Done.
    @ViewBuilder let buttons: Buttons

    private static var color: Color { Color(white: 0.085) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { model.closePanel() }.accessibilityHidden(true)
            content.frame(maxHeight: .infinity).safeAreaInset(edge: .bottom, spacing: 0) {   // the text scrolls on under the buttons
                HStack(spacing: 10) {
                    buttons
                    Spacer()
                    if let close {
                        Button(close) { model.closePanel() }.buttonStyle(QuietButton(large: true)).keyboardShortcut(.cancelAction)
                    } else {
                        Button("Done") { model.closePanel() }.buttonStyle(SolidButton()).keyboardShortcut(.cancelAction)
                    }
                    main
                }
                .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 18)
                .background(LinearGradient(stops: [.init(color: Self.color.opacity(0), location: 0), .init(color: Self.color, location: 0.45)],
                                           startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
            }
            .frame(maxWidth: width, maxHeight: height)
            .background(Self.color)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
            .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }
}

struct PanelView: View {
    @Environment(AppModel.self) private var model
    let panel: Panel

    var body: some View {
        switch panel {
        case .news(let reading): NewsPanel(reading: reading)
        case .achievements(let game, let name, let id): AchievementsPanel(game: game, name: name, start: id)
        case .update(let update): UpdatePanel(update: update)
        case .agreements(let game, let name, let list): AgreementPanel(game: game, name: name, list: list)
        case .saveConflict(let conflict): SaveConflictPanel(conflict: conflict)
        case .mods(let game): ModsPanel(game: model.games.first { $0.id == game.id } ?? game)   // as it is now
        case .report(let game, let problem): ReportPanel(game: game, problem: problem)
        case .syncFailed(let game, let name): SyncFailedPanel(game: game, name: name)
        case .friend(let friend): FriendPanel(friend: friend)
        }
    }
}
