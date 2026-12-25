import SwiftUI

/// Where Port opens in the sidebar style: the game to get back to, the rest of what is installed, and their news.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    /// When each game was played, once that has been read.
    @State private var played: [Int: GameDetails]?
    @State private var accent = GameAccent.plain
    @State private var news: [News] = []
    @State private var week: PlayTime?
    @State private var achievements: (latest: [Achievement], next: [Achievement]) = ([], [])
    @State private var friends = Friends.latest
    @State private var friendsAsked = Date.distantPast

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
                    if model.settings.showsFriends, let friends, !friends.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            title("Friends")
                            FriendsCard(friends: friends)
                        }
                        .padding(.horizontal, 32)
                    }
                    if model.settings.showsThisWeek, let week, week.total >= 60 {
                        VStack(alignment: .leading, spacing: 14) {
                            title("This Week")
                            ThisWeek(time: week, accent: accent)
                        }
                        .padding(.horizontal, 32)
                    }
                    if model.settings.showsAchievements, !(achievements.latest.isEmpty && achievements.next.isEmpty) {
                        VStack(alignment: .leading, spacing: 14) {
                            title("Achievements")
                            AchievementsCard(latest: achievements.latest, next: achievements.next, accent: accent)
                        }
                        .padding(.horizontal, 32)
                    }
                    if model.settings.showsNews, !news.isEmpty { latestNews }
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
            let open = Set(model.states.filter { $0.value == .playing }.keys)
            week = await Task.detached(priority: .userInitiated) { PlayTime.thisWeek(open: open) }.value
            achievements = await Task.detached(priority: .userInitiated) { Achievement.overview(of: ids) }.value
        }
        .task(id: "\(model.games.map(\.id).sorted()) \(model.settings.showsNews)") {
            while model.settings.showsNews, !Task.isCancelled {
                if !model.states.values.contains(.playing) {   // nobody is looking then
                    let found = await News.latest(for: model.games.map(\.id))
                    if !Task.isCancelled, !found.isEmpty, found != news { withAnimation(.easeOut(duration: 0.2)) { news = found } }
                }
                try? await Task.sleep(for: .seconds(1800))
            }
        }
        .task(id: "\(model.settings.showsFriends) \(model.steamIsRunning)") {
            // Steam knows who is online only while it runs, and tells of a change only when asked.
            let shows = model.settings.showsFriends && (model.steamIsRunning || Friends.preview != nil)
            if !shows, friends != nil { withAnimation(.easeOut(duration: 0.2)) { friends = nil } }
            while shows, !Task.isCancelled {
                if NSApp.isActive || Friends.preview != nil { await askFriends() }   // nobody is looking otherwise
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Back from a game, say: what was shown is as old as the last look.
            guard model.settings.showsFriends, model.steamIsRunning, Date().timeIntervalSince(friendsAsked) > 10 else { return }
            Task { await askFriends() }
        }
    }

    private func askFriends() async {
        friendsAsked = Date()
        var known = Dictionary(model.games.map { ($0.id, $0.name) }) { first, _ in first }
        for game in model.catalog?.games ?? [] where known[game.id] == nil { known[game.id] = game.name }
        let found = await Friends.load(known: known)
        guard !Task.isCancelled, model.steamIsRunning || Friends.preview != nil, found != friends else { return }
        withAnimation(.easeOut(duration: 0.2)) { friends = found }
    }

    @ViewBuilder private func latest(_ game: Game) -> some View {
        if model.settings.largeHomeBanner { banner(game) } else { card(game) }
    }

    /// How Home began up to 1.4: the banner edge to edge, as on the game's own page.
    private func banner(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GameBanner(id: game.id, name: game.name) { banner in
                Task { await GameAccent.fadeIn(for: game.id, orFrom: banner) { accent = $0 } }
            }
            VStack(alignment: .leading, spacing: 16) {
                if let line = summary(game) { Text(line).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)) }
                StuckNotice(game: game)
                HStack(spacing: 10) {
                    LaunchButtons(game: game, accent: accent)
                    Button("Game Page") { model.viewing = game.id }.buttonStyle(QuietButton(large: true))
                }
            }
            .padding(.horizontal, 32).padding(.top, 18)
        }
        .onAppear { if let known = GameAccent.known[game.id] { accent = known } }
        .id(game.id)
    }

    private func card(_ game: Game) -> some View {
        // A card under a heading of Home's own, so that this is plainly Home and not the game's page.
        VStack(alignment: .leading, spacing: 14) {
            title(model.states[game.id] == nil ? "Continue Playing" : "Now Playing")
            GameBanner(id: game.id, name: game.name, isCard: true, caption: summary(game)) { banner in
                Task { await GameAccent.fadeIn(for: game.id, orFrom: banner) { accent = $0 } }
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 12) {
                    StuckNotice(game: game)
                    HStack(spacing: 10) {
                        Button("Game Page") { model.viewing = game.id }.buttonStyle(QuietButton(large: true))
                        LaunchButtons(game: game, accent: accent)
                    }
                }
                .padding(20)
                .animation(.snappy(duration: 0.3), value: model.states[game.id])
            }
        }
        .padding(.horizontal, 32).padding(.top, 22)
        .onAppear { if let known = GameAccent.known[game.id] { accent = known } }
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

    private var latestNews: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("What's New").padding(.horizontal, 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(news) { item in
                        ArtCard(name: item.title, ratio: 16 / 9) {
                            model.open(.news(Reading(game: item.game, name: name(of: item), post: item)))
                        } art: {
                            NewsArt(post: item, side: 640) { ArtName(name: item.title) }
                        } caption: {
                            Text([name(of: item), item.date.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                        .frame(width: 264)
                        .help(item.title)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    private func name(of post: News) -> String? { model.games.first { $0.id == post.game }?.name }

    private func title(_ text: String) -> some View { Text(text).font(.system(size: 17, weight: .semibold)) }
}
