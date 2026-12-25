import SwiftUI

/// A friend: what they are doing now, and what they played lately.
struct FriendPanel: View {
    @Environment(AppModel.self) private var model
    let friend: Friend
    @State private var profile: FriendProfile?
    @State private var hasAsked = false

    var body: some View {
        PanelFrame(height: 620, width: 560) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if let game = friend.game, friend.isPlaying {
                        section("Playing Now") { GameRow(id: game, name: friend.gameName ?? "A game", detail: nil, picture: Self.picture(game)) }
                    }
                    if let profile, !profile.played.isEmpty {
                        section("Played Lately") {
                            ForEach(profile.played) { game in
                                GameRow(id: game.id, name: game.name, detail: Self.hours(game), picture: game.picture)
                            }
                        }
                    } else if let note {
                        Text(note).font(.system(size: 13)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    } else if !hasAsked {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 20)
                    }
                }
                .padding(28)
            }
            .task(id: friend.id) {
                profile = await FriendProfile.load(for: friend.id)
                hasAsked = true
            }
        } buttons: {
            Button("Chat in Steam") { model.closePanel(); model.chat(with: friend.id) }.buttonStyle(QuietButton(large: true))
            if let page = friend.profile {
                Button("Steam Profile") { NSWorkspace.shared.open(page) }.buttonStyle(QuietButton(large: true))
                    .help("Their page on Steam's website")
            }
        }
    }

    /// Why there are no games to show.
    private var note: String? {
        guard hasAsked else { return nil }
        guard let profile else { return "Steam's website couldn't be reached." }
        if profile.isPrivate { return "\(friend.name) keeps their profile private, so Steam doesn't say what they play." }
        return "\(friend.name) hasn't played anything in the last two weeks, or keeps their games private."
    }

    private var header: some View {
        HStack(spacing: 18) {
            Picture(url: friend.avatar, side: 256, blur: 10) {
                Image(systemName: "person.fill").font(.system(size: 30)).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.raised)
            }
            .frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(friend.name).font(.system(size: 22, weight: .bold)).lineLimit(1)
                HStack(spacing: 6) {
                    if friend.isPlaying { Circle().fill(Theme.live).frame(width: 7, height: 7) }
                    Text(friend.line).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                if let since = profile?.memberSince {
                    Text("On Steam since \(since)").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim).padding(.bottom, 6)
            rows()
        }
    }

    private static func picture(_ game: Int) -> URL? { URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(game)/header.jpg") }

    private static func hours(_ game: FriendProfile.Played) -> String {
        func label(_ hours: Double) -> String { hours < 10 ? hours.formatted(.number.precision(.fractionLength(0...1))) : hours.formatted(.number.precision(.fractionLength(0))) }
        return "\(label(game.recent)) hr in the last two weeks  ·  \(label(game.total)) hr in all"
    }
}

/// A game on a friend's page. A click opens it in Port: its page when it is yours, the store's otherwise.
private struct GameRow: View {
    @Environment(AppModel.self) private var model
    let id: Int
    let name: String
    let detail: String?
    let picture: URL?
    @State private var isHovering = false

    private var mine: Game? { model.games.first { $0.id == id } }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Picture(url: picture, side: 460, blur: 8)
                    .frame(width: 107, height: 50).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    if let detail { Text(detail).font(.system(size: 11.5)).foregroundStyle(Theme.dim).monospacedDigit().lineLimit(1) }
                }
                Spacer(minLength: 8)
                if mine != nil { Text("In your library").font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize() }
            }
            .padding(8)
            .background(Color.white.opacity(isHovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .onHover { isHovering = $0 }
        .help(mine == nil ? "See \(name) in Discover" : "Open \(name)")
    }

    private func open() {
        model.closePanel()
        if let mine { (model.isDiscovering, model.viewing) = (false, mine.id); return }
        model.isDiscovering = true
        Task { if let game = await Store.games([id], filtered: false).first { model.previewing = game } }
    }
}
