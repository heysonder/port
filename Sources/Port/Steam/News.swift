import Foundation

/// Something a game's makers posted: an update, an event or an announcement.
struct News: Identifiable, Equatable, Sendable {
    let id: String
    let game: Int
    let title: String
    let date: Date
    let image: URL?
    /// Whether it says what changed in the game, rather than announcing something.
    let isUpdate: Bool
    /// In Steam's own markup, which PostText reads.
    let body: String
    /// How it begins, for a list.
    let opening: String?

    var page: URL? { URL(string: "https://store.steampowered.com/news/app/\(game)/view/\(id)") }

    /// The latest for these games, newest first: a few from each, so one that posts every day doesn't push out the others.
    static func latest(for games: [Int]) async -> [News] {
        let found = await withTaskGroup(of: [News].self) { group in
            for game in games.filter({ StoreKind(of: $0) == .steam }).prefix(12) { group.addTask { await posts(of: game, count: 4) } }
            return await group.reduce(into: []) { $0 += $1 }
        }
        return Array(found.filter { $0.date > .now.addingTimeInterval(-90 * 86400) }.sorted { $0.date > $1.date }.prefix(10))
    }

    /// What was last fetched for each game, so its page shows it at once when it is opened again.
    @MainActor private static var kept: [Int: (at: Date, posts: [News])] = [:]

    @MainActor static func kept(for game: Int) -> [News]? { kept[game]?.posts }

    /// A game's posts: those fetched in the last ten minutes, or fetched now.
    @MainActor static func recentPosts(of game: Int) async -> [News] {
        if let kept = kept[game], Date().timeIntervalSince(kept.at) < 600 { return kept.posts }
        let found = await posts(of: game)
        if !found.isEmpty { kept[game] = (Date(), found) }
        return found.isEmpty ? kept[game]?.posts ?? [] : found
    }

    /// What one game's makers posted, newest first. Steam gives this to anyone, so it needs no signing in.
    static func posts(of game: Int, count: Int = 40) async -> [News] {
        guard StoreKind(of: game) == .steam else { return [] }
        let address = "https://store.steampowered.com/events/ajaxgetpartnereventspageable/?clan_accountid=0&appid=\(game)&offset=0&count=\(count)&l=english"
        guard let url = URL(string: address), let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return await Task.detached(priority: .userInitiated) {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return (json?["events"] as? [[String: Any]] ?? []).compactMap { News($0, game: game) }.sorted { $0.date > $1.date }
        }.value
    }

    private init?(_ event: [String: Any], game: Int) {
        guard let id = event["gid"] as? String, let began = event["rtime32_start_time"] as? Double, began < Date.now.timeIntervalSince1970,
              let title = (event["event_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        let announcement = event["announcement_body"] as? [String: Any]
        (self.id, self.game, self.title, date) = (id, game, title, Date(timeIntervalSince1970: began))
        isUpdate = [12, 13, 14].contains(event["event_type"] as? Int)   // Steam's small, regular and major updates
        body = announcement?["body"] as? String ?? ""
        opening = PostText.pieces(of: String(body.prefix(2000))).lazy.compactMap { piece in
            switch piece {
            case .text(let text), .item(let text, _, _): String(text.characters).trimmingCharacters(in: CharacterSet(charactersIn: "- ").union(.whitespaces))
            default: nil
            }
        }.first { $0.count > 12 }
        // Its pictures are listed by language, English first.
        let extra = (event["jsondata"] as? String)?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let names = ["localized_capsule_image", "localized_title_image"].compactMap { (extra?[$0] as? [Any])?.first as? String }
        image = if let clan = announcement?["clanid"] as? String, let name = names.first {
            URL(string: "https://clan.akamai.steamstatic.com/images/\(clan)/\(name)")
        } else { nil }
    }
}
