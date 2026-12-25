import Foundation

/// How a game plays, from the Gameplay section of its Wikipedia article. Store pages sell a game; this explains it.
struct Gameplay: Codable, Equatable {
    let text: String
    let page: URL

    /// Wikidata records each game's Steam app ID, so the article is matched by number and never guessed from a
    /// name. Nil when there is no article, or it has no such section. Found text is kept for a month.
    static func load(for id: Int) async -> Gameplay? {
        guard StoreKind(of: id) == .steam else { return nil }
        let file = Paths.details.appendingPathComponent("\(id)-gameplay.json")
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Gameplay.self, from: $0) }
        let age = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date).map { -$0.timeIntervalSinceNow }
        if let saved, let age, age < 30 * 86400 { return saved }
        guard let found = await fetch(id) else { return saved }
        try? FileManager.default.createDirectory(at: Paths.details, withIntermediateDirectories: true)
        try? JSONEncoder().encode(found).write(to: file)
        return found
    }

    private static func fetch(_ id: Int) async -> Gameplay? {
        let search = await json("www.wikidata.org", ["action": "query", "list": "search", "srsearch": "haswbstatement:P1733=\(id)"])
        guard let hits = (search?["query"] as? [String: Any])?["search"] as? [[String: Any]],
              let item = hits.first?["title"] as? String else { return nil }
        let entity = await json("www.wikidata.org", ["action": "wbgetentities", "ids": item, "props": "sitelinks", "sitefilter": "enwiki"])
        guard let links = ((entity?["entities"] as? [String: Any])?[item] as? [String: Any])?["sitelinks"] as? [String: Any],
              let title = (links["enwiki"] as? [String: Any])?["title"] as? String else { return nil }
        let article = await json("en.wikipedia.org", ["action": "query", "prop": "extracts", "explaintext": "1", "redirects": "1", "titles": title])
        guard let page = ((article?["query"] as? [String: Any])?["pages"] as? [[String: Any]])?.first,
              let extract = page["extract"] as? String, let text = section(of: extract),
              let path = title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/wiki/\(path)") else { return nil }
        return Gameplay(text: text, page: url)
    }

    /// The section's opening paragraphs, up to about 1,500 characters.
    private static func section(of extract: String) -> String? {
        guard let start = extract.range(of: "\n== Gameplay ==\n") else { return nil }
        let rest = extract[start.upperBound...]
        let body = rest.range(of: "\n== ").map { rest[..<$0.lowerBound] } ?? rest
        var kept: [String] = [], length = 0
        for line in body.split(separator: "\n") where !line.hasPrefix("=") {
            if length > 0, length + line.count > 1500 { break }
            kept.append(String(line))
            length += line.count
        }
        return kept.isEmpty ? nil : kept.joined(separator: "\n\n")
    }

    private static func json(_ host: String, _ query: [String: String]) async -> [String: Any]? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/w/api.php"
        components.queryItems = (query.merging(["format": "json", "formatversion": "2"]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url, let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
