import Foundation

/// An achievement and how far along it is, from what Steam keeps on this Mac for each game.
struct Achievement: Identifiable, Equatable, Sendable {
    let id: String
    let game: Int
    let name: String
    let detail: String
    let image: URL?
    let unlocked: Date?
    let current: Double
    let goal: Double
    /// How many of the game's players have it, in percent.
    var players: Double
    /// Its makers would rather you found out by yourself.
    var isSecret = false

    var progress: Double? { goal > 1 && current > 0 ? min(current / goal, 1) : nil }

    /// The last few you got, and the ones nearest: those already under way, then those most players get.
    static func overview(of games: [Int]) -> (latest: [Achievement], next: [Achievement]) {
        let all = games.map(load)
        let latest = all.flatMap(\.got).sorted { ($0.unlocked ?? .distantPast) > ($1.unlocked ?? .distantPast) }
        let next = all.flatMap { $0.left.sorted(by: nearer).prefix(2) }.sorted(by: nearer)   // two from a game at most, for some variety
        return (Array(latest.prefix(3)), Array(next.prefix(3)))
    }

    private static func nearer(_ first: Achievement, _ second: Achievement) -> Bool {
        (first.progress ?? 0, first.players) > (second.progress ?? 0, second.players)
    }

    private static func load(_ game: Int) -> (got: [Achievement], left: [Achievement]) {
        guard let file = GameDetails.account?.appendingPathComponent("config/librarycache/\(game).json"), let data = try? Data(contentsOf: file),
              let pairs = try? JSONSerialization.jsonObject(with: data) as? [[Any]],
              let pair = pairs.first(where: { $0.count == 2 && $0[0] as? String == "achievements" }),
              let sections = (pair[1] as? [String: Any])?["data"] as? [String: Any] else { return ([], []) }
        func read(_ name: String) -> [Achievement] { (sections[name] as? [[String: Any]] ?? []).compactMap { Achievement($0, game: game) } }
        return (read("vecHighlight").filter { $0.unlocked != nil }, read("vecUnachieved"))
    }

    /// Every achievement a game has: yours newest first, then the rest, nearest first. Steam keeps the whole list once
    /// the game has been opened; before that there are only the ones its library page shows.
    static func all(of game: Int) async -> [Achievement] {
        async let shares = players(of: game)
        var found = await Task.detached(priority: .userInitiated) { complete(game) ?? { $0.got + $0.left }(load(game)) }.value
        let known = await shares
        for index in found.indices { if let share = known[found[index].key] { found[index].players = share } }
        return found.filter { $0.unlocked != nil }.sorted { $0.unlocked! > $1.unlocked! } + found.filter { $0.unlocked == nil }.sorted(by: nearer)
    }

    /// Steam's name for it within the game.
    private var key: String { String(id.drop { $0 != " " }.dropFirst()) }

    private static func complete(_ game: Int) -> [Achievement]? {
        guard let account = GameDetails.account?.lastPathComponent else { return nil }
        let folder = Paths.steam.appendingPathComponent("appcache/stats")
        func read(_ name: String, _ root: String) -> BinaryVDF.Table? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
            var reader = BinaryVDF(data)
            return reader.table()?.table(root)
        }
        guard let groups = read("UserGameStatsSchema_\(game).bin", "\(game)")?.table("stats") else { return nil }
        let times = read("UserGameStats_\(account)_\(game).bin", "cache")
        let underWay = Dictionary(load(game).left.map { ($0.key, $0) }) { first, _ in first }
        var found: [Achievement] = []
        for (group, value) in groups.values {
            for (bit, item) in (value as? BinaryVDF.Table)?.table("bits")?.values ?? [:] {
                guard let item = item as? BinaryVDF.Table, let key = item.string("name"), let display = item.table("display") else { continue }
                func words(_ name: String) -> String { display.table(name)?.string("english") ?? display.string(name) ?? "" }
                let time = times?.table(group)?.table("AchievementTimes")?.number(bit)
                let unlocked = time.flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil }
                let icon = (display.string(unlocked == nil ? "icon_gray" : "icon") ?? display.string("icon")).map { $0.contains(".") ? $0 : $0 + ".jpg" }
                found.append(Achievement(id: "\(game) \(key)", game: game, name: words("name"), detail: words("desc"),
                                         image: icon.flatMap { URL(string: "https://shared.steamstatic.com/community_assets/images/apps/\(game)/\($0)") },
                                         unlocked: unlocked, current: underWay[key]?.current ?? 0, goal: underWay[key]?.goal ?? 0,
                                         players: underWay[key]?.players ?? 0, isSecret: unlocked == nil && display.number("hidden") == 1))
            }
        }
        return found.isEmpty ? nil : found
    }

    /// What share of players has each, which Steam tells anyone.
    private static func players(of game: Int) async -> [String: Double] {
        guard let url = URL(string: "https://api.steampowered.com/ISteamUserStats/GetGlobalAchievementPercentagesForApp/v2/?gameid=\(game)"),
              let (data, _) = try? await URLSession.shared.data(from: url), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = (json["achievementpercentages"] as? [String: Any])?["achievements"] as? [[String: Any]] else { return [:] }
        return Dictionary(items.compactMap { item in
            guard let name = item["name"] as? String, let share = item["percent"] as? Double ?? (item["percent"] as? String).flatMap(Double.init) else { return nil }
            return (name, share)
        }) { first, _ in first }
    }

    /// Guides players wrote: about this one, or for getting them all.
    var guides: URL? { Self.guides(game, "searchText=\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")") }
    static func guides(for game: Int) -> URL? { guides(game, "requiredtags%5B%5D=Achievements") }
    private static func guides(_ game: Int, _ query: String) -> URL? {
        URL(string: "https://steamcommunity.com/app/\(game)/guides/?browsefilter=toprated&\(query)")
    }
}

/// The game page's achievements (GameDetails.Achievement) take their pictures from the same rule.
func achievementPicture(_ address: String?, game: Int) -> URL? { address.flatMap { Achievement.picture($0, game: game) } }

extension Achievement {
    /// An achievement picture's address as Steam notes it, made one Port can load. Every reader of achievements goes
    /// through here: the game page once took Steam's notes as they were and showed empty tiles.
    /// Steam notes a picture it has its own copy of at an address only its own window can open ("steamloopback.host");
    /// the same file is on Steam's picture server under the same name.
    static func picture(_ address: String, game: Int) -> URL? {
        guard let url = URL(string: address) else { return nil }
        return loadable(url, game: game)
    }

    static func loadable(_ url: URL, game: Int?) -> URL? {
        guard url.host == "steamloopback.host" else { return url }
        let parts = url.pathComponents
        // .../achievements/<game>/<file>: the game is in the address too, should the caller not know it.
        guard let app = game ?? parts.dropLast().last.flatMap({ Int($0) }) else { return nil }
        return URL(string: "https://shared.steamstatic.com/community_assets/images/apps/\(app)/\(url.lastPathComponent)")
    }
}

private extension Achievement {

    init?(_ item: [String: Any], game: Int) {
        guard let id = item["strID"] as? String, let name = item["strName"] as? String, !name.isEmpty else { return nil }
        let got = item["bAchieved"] as? Bool == true
        if !got, item["bHidden"] as? Bool == true { return nil }   // meant to be a surprise
        self.init(id: "\(game) \(id)", game: game, name: name, detail: item["strDescription"] as? String ?? "",
                  image: (item["strImage"] as? String).flatMap { Self.picture($0, game: game) },
                  unlocked: got ? (item["rtUnlocked"] as? Double).map(Date.init(timeIntervalSince1970:)) : nil,
                  current: item["flCurrentProgress"] as? Double ?? 0, goal: item["flMaxProgress"] as? Double ?? 0, players: item["flAchieved"] as? Double ?? 0)
    }
}
