import Foundation

/// A Steam friend who is online.
struct Friend: Identifiable, Equatable {
    /// The short form of their Steam ID.
    let id: Int
    let name: String
    let avatar: URL?
    /// What they are playing, if anything.
    let game: String?

    var profile: URL? { URL(string: "https://steamcommunity.com/profiles/\(76_561_197_960_265_728 + id)") }
}

/// Who is online. Steam keeps the list of friends on this Mac, and its public mini profiles (what its website shows
/// when pointing at a name) say who is on, without signing in. Someone whose profile is private looks offline there.
enum Friends {
    static func online() async -> [Friend] {
        let ids = await Task.detached(priority: .utility) { list() }.value.prefix(200)
        let found = await withTaskGroup(of: Friend?.self) { group in
            var waiting = ids.makeIterator(), friends: [Friend] = []
            for _ in 0..<6 { if let id = waiting.next() { group.addTask { await look(up: id) } } }   // a few at a time
            for await friend in group {
                if let friend { friends.append(friend) }
                if let id = waiting.next() { group.addTask { await look(up: id) } }
            }
            return friends
        }
        return found.sorted { ($0.game == nil ? 1 : 0, $0.name.lowercased()) < ($1.game == nil ? 1 : 0, $1.name.lowercased()) }
    }

    /// The entries in localconfig.vdf's friends section that are numbered; the account's own is among them.
    private static func list() -> [Int] {
        guard let account = GameDetails.account, let text = try? String(contentsOf: account.appendingPathComponent("config/localconfig.vdf"), encoding: .utf8),
              let section = text.range(of: #"\n(\t+)"friends"\s*\n\1\{[\s\S]*?\n\1\}"#, options: .regularExpression),
              let entry = try? NSRegularExpression(pattern: #"\n\t+"(\d{2,})"\s*\n\t+\{"#) else { return [] }
        let friends = String(text[section])
        return entry.matches(in: friends, range: NSRange(friends.startIndex..., in: friends))
            .compactMap { Range($0.range(at: 1), in: friends).flatMap { Int(friends[$0]) } }
            .filter { String($0) != account.lastPathComponent }
    }

    private static func look(up id: Int) async -> Friend? {
        guard let page = await fetch("https://steamcommunity.com/miniprofile/\(id)"),
              String(decoding: page, as: UTF8.self).range(of: #"class="persona (online|in-game)""#, options: .regularExpression) != nil,
              let data = await fetch("https://steamcommunity.com/miniprofile/\(id)/json/"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = json["persona_name"] as? String else { return nil }
        return Friend(id: id, name: name, avatar: (json["avatar_url"] as? String).flatMap(URL.init(string:)),
                      game: (json["in_game"] as? [String: Any])?["name"] as? String)
    }

    private static func fetch(_ address: String) async -> Data? {
        guard let url = URL(string: address) else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
