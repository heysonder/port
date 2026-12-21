import SwiftUI

/// Steam has two saves of a game that disagree, and won't start it until one is chosen. Port asks here, and passes
/// the answer to Steam (`SteamDoor`).
struct SaveConflictPanel: View {
    @Environment(AppModel.self) private var model
    let conflict: SaveConflict

    @State private var icon: CGImage?
    @State private var chosen: SteamDoor.Reply?
    /// Whether one of the buttons dealt with it. Closing the panel any other way calls the launch off, so that it
    /// isn't left waiting behind a question nobody can see.
    @State private var settled = false

    var body: some View {
        PanelFrame(height: 334, close: "Don't Play", main: AnyView(play)) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    Group {
                        if let icon { Image(decorative: icon, scale: 2).resizable().interpolation(.high) } else { Theme.raised }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(conflict.name) has two different saves")
                            .font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        Text("The save on this Mac and the one in Steam Cloud don't match. Choose the one to play with. The other is replaced. Steam restarts to take your answer, which takes a moment.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 12) {
                    choice(.keepMac, symbol: "laptopcomputer", title: "This Mac", date: conflict.mac)
                    choice(.keepCloud, symbol: "icloud", title: "Steam Cloud", date: conflict.cloud)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(28)
        } buttons: {
            Button("Ask in Steam") { settled = true; model.askInSteam() }.buttonStyle(QuietButton(large: true))
        }
        .task { icon = await Task.detached { [game = conflict.game] in GameShortcuts.icon(for: game, side: 112) }.value }
        .onAppear { chosen = conflict.newer }
        .onDisappear { if !settled { model.dontPlay(conflict.game) } }
    }

    private func choice(_ keep: SteamDoor.Reply, symbol: String, title: String, date: Date?) -> some View {
        let isChosen = chosen == keep
        return Button { chosen = keep } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(isChosen ? Color.white : Theme.dim)
                    Spacer()
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.system(size: 17))
                        .foregroundStyle(isChosen ? Color.white : Theme.dim.opacity(0.6))
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        if conflict.newer == keep {
                            Text("Newer").font(.system(size: 10.5, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(date.map { "Saved \($0.formatted(.relative(presentation: .named))), \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Steam has no date for it")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(isChosen ? 0.09 : 0.04), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(isChosen ? 0.55 : 0), lineWidth: 1.5) }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)\(conflict.newer == keep ? ", newer" : "")").accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var play: some View {
        Button(chosen == .keepCloud ? "Play with Cloud Save" : "Play with Mac Save") {
            if let chosen { settled = true; model.answer(conflict.game, with: chosen) }
        }
        .buttonStyle(SolidButton()).keyboardShortcut(.defaultAction).disabled(chosen == nil)
    }
}

/// A game's two saves, of which one has to be chosen before the game starts.
struct SaveConflict: Equatable {
    let game: Int
    let name: String
    let mac: Date?
    let cloud: Date?

    /// Nil when Steam gave no times, or the same one twice: then nothing is chosen for the player.
    var newer: SteamDoor.Reply? {
        guard let mac, let cloud, mac != cloud else { return nil }
        return mac > cloud ? .keepMac : .keepCloud
    }
}
