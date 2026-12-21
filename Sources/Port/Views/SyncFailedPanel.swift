import SwiftUI

/// Steam couldn't sync a game's saves with Steam Cloud, and won't start it until it is told to play anyway. Port asks
/// here. Trying again comes first: Steam is started afresh for it, which also brings back a Steam that has lost its
/// connection, and nothing can be lost by it.
struct SyncFailedPanel: View {
    @Environment(AppModel.self) private var model
    let game: Int
    let name: String

    @State private var icon: CGImage?
    /// Whether one of the buttons dealt with it; closing the panel any other way calls the launch off.
    @State private var settled = false

    var body: some View {
        PanelFrame(height: 210, close: "Don't Play", main: AnyView(retry)) {
            HStack(alignment: .top, spacing: 16) {
                Group {
                    if let icon { Image(decorative: icon, scale: 2).resizable().interpolation(.high) } else { Theme.raised }
                }
                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Steam couldn't sync your \(name) saves")
                        .font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Text("Try again to restart Steam and sync first. If you play anyway, progress from another computer may be missing, and you could lose it for good.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(28)
        } buttons: {
            Button("Play Anyway") { settled = true; model.answer(game, with: .playAnyway) }.buttonStyle(QuietButton(large: true))
        }
        .task { icon = await Task.detached { [game] in GameShortcuts.icon(for: game, side: 112) }.value }
        .onDisappear { if !settled { model.dontPlay(game) } }
    }

    private var retry: some View {
        Button("Try Again") { settled = true; model.syncAgain(game) }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
    }
}
