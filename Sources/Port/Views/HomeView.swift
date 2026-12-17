import SwiftUI

/// Where Port opens in the sidebar style: the game to get back to, the rest of what is installed, and who is online.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    /// When each game was played, once that has been read.
    @State private var played: [Int: GameDetails]?
    @State private var accent = GameAccent.plain
    @State private var friends: [Friend] = []

    /// One that is open comes first, then the latest played.
    private var games: [Game] {
        model.games.sorted { first, second in
            let open = (model.states[first.id] != nil, model.states[second.id] != nil)
            if open.0 != open.1 { return open.0 }
            return (played?[first.id]?.lastPlayed ?? .distantPast) > (played?[second.id]?.lastPlayed ?? .distantPast)
        }
    }

    var body: some View {
        ScrollView {
            if played != nil, let game = games.first {
                VStack(alignment: .leading, spacing: 34) {
                    latest(game)
                    if games.count > 1 { others }
                    if !friends.isEmpty { online }
                }
                .padding(.bottom, 40)
            }
        }
        .toolbarBackground(.visible, for: .windowToolbar)
        .navigationTitle("Home")
        .task(id: "\(model.games.map(\.id)) \(model.states.count)") {   // playing changes both the order and the times
            let ids = model.games.map(\.id)
            played = await Task.detached(priority: .userInitiated) {
                Dictionary(ids.map { ($0, GameDetails.played($0)) }) { first, _ in first }
            }.value
        }
        .task {
            while !Task.isCancelled {
                if !model.states.values.contains(.playing) {   // nobody is looking then
                    let found = await Friends.online()
                    if !Task.isCancelled, found != friends { withAnimation(.easeOut(duration: 0.2)) { friends = found } }
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func latest(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GameBanner(id: game.id, name: game.name) { banner in
                Task { accent = await GameAccent.load(for: game.id, orFrom: banner) }
            }
            VStack(alignment: .leading, spacing: 16) {
                if let line = summary(game) { Text(line).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)) }
                HStack(spacing: 10) {
                    LaunchButtons(game: game, accent: accent)
                    Button("Game Page") { model.viewing = game.id }.buttonStyle(QuietButton(large: true))
                }
            }
            .padding(.horizontal, 32).padding(.top, 18)
        }
        .id(game.id)
    }

    private func summary(_ game: Game) -> String? {
        let details = played?[game.id]
        let parts = [model.states[game.id] == nil ? lastPlayed(game).map { "Last played \($0)" } : nil, details?.playtime.map { "\($0) in all" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    private func lastPlayed(_ game: Game) -> String? { played?[game.id]?.lastPlayed?.formatted(.relative(presentation: .named)) }

    private var others: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Your Games").padding(.horizontal, 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(games.dropFirst()) { game in
                        ArtCard(name: game.name, ratio: 2 / 3) { model.viewing = game.id } art: { Poster(game: game) } caption: {
                            Text(game.downloadStatus ?? lastPlayed(game) ?? "Not played yet")
                                .font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                        .frame(width: 150)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    private var online: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Friends Online").padding(.horizontal, 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) { ForEach(friends) { FriendChip(friend: $0) } }
                    .padding(.horizontal, 32)
            }
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.system(size: 17, weight: .semibold)) }
}

/// Who a friend is and what they are playing. Opens their Steam profile in the browser.
private struct FriendChip: View {
    let friend: Friend
    @State private var isHovering = false

    var body: some View {
        Button { if let profile = friend.profile { NSWorkspace.shared.open(profile) } } label: {
            HStack(spacing: 11) {
                Picture(url: friend.avatar, side: 128, blur: 8)
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(Theme.live).frame(width: 10, height: 10)
                            .padding(2).background(Theme.background, in: Circle()).offset(x: 2, y: 2)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(friend.name).font(.system(size: 13, weight: .medium))
                    Text(friend.game.map { "Playing \($0)" } ?? "Online").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
                .lineLimit(1).frame(maxWidth: 190, alignment: .leading)
            }
            .padding(.leading, 10).padding(.trailing, 16).padding(.vertical, 10)
            .background(Color.white.opacity(isHovering ? 0.10 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open \(friend.name)'s Steam profile")
    }
}
