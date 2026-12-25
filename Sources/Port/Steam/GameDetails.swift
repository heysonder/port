import AppKit

/// What a game's page shows. Steam's own files on this Mac come first (they know what you have played), and the
/// store fills in what they leave out. Anything that can't be found is left off the page.
struct GameDetails: Equatable {
    struct Achievement: Equatable, Identifiable {
        let id: String
        let name: String
        let detail: String
        let image: URL?
    }

    var summary: String?
    var developers: [String] = []
    var publishers: [String] = []
    var genres: [String] = []
    /// The store's longer description, as plain text.
    var about: String?
    /// What the store lists the game as having: co-op, controller support and so on.
    var features: [String] = []
    var screenshots: [URL] = []
    /// The date it came out, or is due to.
    var released: String?
    var isUnreleased = false
    var minutesPlayed: Int?
    var lastPlayed: Date?
    var achieved = 0
    var achievements = 0
    /// Achievements you have, as Steam picks them for its own page.
    var highlights: [Achievement] = []

    var playtime: String? {
        guard let minutesPlayed, minutesPlayed > 0 else { return nil }
        if minutesPlayed < 60 { return "\(minutesPlayed) min" }
        return (Double(minutesPlayed) / 60).formatted(.number.precision(.fractionLength(minutesPlayed < 600 ? 1 : 0))) + " hours"
    }

    /// Only when and how long it has been played, which Steam keeps on this Mac.
    static func played(_ id: Int) -> GameDetails {
        var details = GameDetails()
        guard StoreKind(of: id) == .steam else { details.readPlayLog(id); return details }
        details.readPlaytime(id)
        return details
    }

    static func load(for id: Int) async -> GameDetails {
        var details = GameDetails()
        if StoreKind(of: id) != .steam {
            let game = Stores.record(of: id)
            details.summary = game?.summary.flatMap(plain)
            details.developers = [game?.developer].compactMap { $0 }
            details.readPlayLog(id)
            return details
        }
        details.readLibraryCache(id)
        details.readPlaytime(id)
        if let store = await storeData(for: id) { details.fill(from: store) }
        return details
    }

    private mutating func readPlayLog(_ id: Int) {
        let sessions = PlayLog.sessions().filter { $0.game == id }
        guard !sessions.isEmpty else { return }
        minutesPlayed = Int((sessions.reduce(0) { $0 + $1.to.timeIntervalSince($1.from) } / 60).rounded())
        lastPlayed = sessions.map(\.to).max()
    }

    // MARK: Steam's files

    /// The signed-in account's folder: the one Steam wrote to last, since an account used before keeps its own.
    static var account: URL? {
        let root = Paths.steam.appendingPathComponent("userdata")
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        func written(_ folder: URL) -> Date? {
            let file = folder.appendingPathComponent("config/localconfig.vdf")
            return (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        }
        return folders.compactMap { folder in written(folder).map { (folder, $0) } }.max { $0.1 < $1.1 }?.0
    }

    /// Steam keeps what its own game page shows as a list of [name, { data }] pairs.
    private mutating func readLibraryCache(_ id: Int) {
        let game = id
        guard let file = Self.account?.appendingPathComponent("config/librarycache/\(id).json"),
              let data = try? Data(contentsOf: file),
              let pairs = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return }
        var sections: [String: [String: Any]] = [:]
        for pair in pairs where pair.count == 2 {
            if let name = pair[0] as? String, let body = pair[1] as? [String: Any] { sections[name] = body["data"] as? [String: Any] }
        }
        let names: (Any?) -> [String] = { ($0 as? [[String: Any]] ?? []).compactMap { $0["strName"] as? String } }
        developers = names(sections["associations"]?["rgDevelopers"])
        publishers = names(sections["associations"]?["rgPublishers"])
        summary = (sections["descriptions"]?["strSnippet"] as? String).flatMap(Self.plain)
        if let earned = sections["achievements"] {
            achieved = earned["nAchieved"] as? Int ?? 0
            achievements = earned["nTotal"] as? Int ?? 0
            highlights = (earned["vecHighlight"] as? [[String: Any]] ?? []).compactMap { item -> Achievement? in
                guard item["bAchieved"] as? Bool == true, let id = item["strID"] as? String,
                      let name = item["strName"] as? String else { return nil }
                let image: URL? = achievementPicture(item["strImage"] as? String, game: game)
                return Achievement(id: id, name: name, detail: item["strDescription"] as? String ?? "", image: image)
            }
        }
    }

    /// localconfig.vdf mentions an app in several places; the one with its playtime is the one wanted.
    private mutating func readPlaytime(_ id: Int) {
        guard let file = Self.account?.appendingPathComponent("config/localconfig.vdf"),
              let text = try? String(contentsOf: file, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: "\\n(\\t+)\"\(id)\"\\s*\\n\\1\\{(.*?)\\n\\1\\}", options: .dotMatchesLineSeparators)
        else { return }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 2), in: text) else { continue }
            let block = String(text[range])
            if let minutes = VDF.value("Playtime", in: block).flatMap({ Int($0) }) { minutesPlayed = minutes }
            if let seconds = VDF.value("LastPlayed", in: block).flatMap({ Double($0) }), seconds > 0 {
                lastPlayed = Date(timeIntervalSince1970: seconds)
            }
        }
    }

    // MARK: The store

    private mutating func fill(from store: [String: Any]) {
        if summary == nil { summary = (store["short_description"] as? String).flatMap(Self.plain) }
        if developers.isEmpty { developers = store["developers"] as? [String] ?? [] }
        if publishers.isEmpty { publishers = store["publishers"] as? [String] ?? [] }
        genres = (store["genres"] as? [[String: Any]] ?? []).compactMap { $0["description"] as? String }
        about = (store["about_the_game"] as? String).flatMap(Self.text(fromHTML:))
        var seen = Set<String>()
        features = (store["categories"] as? [[String: Any]] ?? []).compactMap { $0["description"] as? String }.filter { seen.insert($0).inserted }
        screenshots = (store["screenshots"] as? [[String: Any]] ?? []).compactMap { ($0["path_full"] as? String).flatMap(URL.init(string:)) }
        let release = store["release_date"] as? [String: Any]
        isUnreleased = release?["coming_soon"] as? Bool == true
        // Until a game is out this can be words, such as "To be announced", which say nothing a date would.
        released = (release?["date"] as? String).flatMap { $0.contains(where: \.isNumber) ? $0 : nil }
    }

    /// The store's answer, kept for a week so a page opens at once and works offline.
    private static func storeData(for id: Int) async -> [String: Any]? {
        let file = Paths.details.appendingPathComponent("\(id).json")
        let saved = try? Data(contentsOf: file)
        let age = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date).map { -$0.timeIntervalSinceNow }
        if let saved, let age, age < 7 * 86400, let parsed = parse(saved, id) { return parsed }
        if let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(id)&l=english"),
           let (data, _) = try? await URLSession.shared.data(from: url), let parsed = parse(data, id) {
            try? FileManager.default.createDirectory(at: Paths.details, withIntermediateDirectories: true)
            try? data.write(to: file)
            return parsed
        }
        return saved.flatMap { parse($0, id) }
    }

    private static func parse(_ data: Data, _ id: Int) -> [String: Any]? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?[String(id)] as? [String: Any])?["data"] as? [String: Any]
    }

    /// The store writes descriptions in HTML, with pictures and videos between the paragraphs. Only the words are kept.
    private static func text(fromHTML html: String) -> String? {
        let steps = [("<li[^>]*>", "\n• "), ("<br[^>]*>|</(p|h[1-6]|ul|ol|div)>", "\n"), ("<[^>]+>", ""), ("[ \\t]+", " "),
                     (" ?\\n ?", "\n"), ("\\n{3,}", "\n\n")]
        return plain(steps.reduce(html) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) })
    }

    /// Store text comes with HTML's stand-ins for a few characters.
    private static func plain(_ text: String) -> String? {
        let result = [("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}
