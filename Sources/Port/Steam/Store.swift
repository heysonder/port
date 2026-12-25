import Foundation

/// A game as the Steam store lists it.
struct StoreGame: Identifiable, Hashable {
    let id: Int
    let name: String
    let summary: String?
    let isFree: Bool
    /// Ready to show, such as "$19.99". Nil when it is free or can't be bought yet.
    let price: String?
    /// What it cost before the discount, such as "$59.99". Nil when it isn't marked down.
    var originalPrice: String? = nil
    let discount: Int?
    /// Steam's words for its reviews, such as "Very Positive".
    let reviews: String?
    let poster: URL?
    /// A wide picture with the title on it.
    let capsule: URL?
    let banner: URL?
    /// Steam has found that it doesn't work on the Steam Deck, which translates Windows games much as Port does.
    let mayNotRun: Bool

    var storePage: URL? { StoreKind(of: id) != .steam ? nil : URL(string: "https://store.steampowered.com/app/\(id)") }
}

enum Store {
    /// One row of the Discover page.
    struct Shelf: Identifiable, Hashable {
        let title: String
        let games: [StoreGame]
        var id: String { title }
    }

    private static let lists: [(title: String, query: [String: String])] = [
        ("Popular Now", ["filter": "topsellers"]),
        (onSale, ["filter": "topsellers", "specials": "1"]),
        ("New and Noteworthy", ["filter": "popularnew", "sort_by": "Released_DESC"]),
        ("Free to Play", ["filter": "topsellers", "maxprice": "free"]),
        ("Play Together", ["filter": "topsellers", "tags": "1685"]),
    ]

    private static var country: String { Locale.current.region?.identifier ?? "US" }

    /// A sale across the whole store, such as the Winter Sale, while it is on.
    struct Sale: Hashable {
        /// As Steam calls it: "Steam Winter Sale".
        let name: String
        /// Steam's picture for it, which has its name and dates on it.
        let art: URL?

        /// The picture for its card: Port's own for the four seasons' sales, with the name on it, or else Steam's.
        var picture: URL? {
            let season = ["winter", "spring", "summer", "autumn"].first { name.localizedCaseInsensitiveContains($0) }
            return season.flatMap { Bundle.main.url(forResource: "sale-\($0)", withExtension: "png") } ?? art
        }
    }

    /// The row the sale's card goes under.
    static let onSale = "On Sale"

    /// The kinds of game the sale's page has a row for, with Steam's tag for each.
    private static let kinds: [(title: String, tag: String)] = [
        ("Action", "19"), ("Adventure", "21"), ("Role-Playing", "122"), ("Strategy", "9"), ("Simulation", "599"),
        ("Indie", "492"), ("Co-op", "1685"), ("Horror", "1667"), ("Racing", "699"), ("Sports", "701"),
    ]

    /// The rows of the Discover page. A game appears only in the first one it belongs to.
    static func shelves() async -> [Shelf] {
        let found = await rows(lists)
        var seen = Set<Int>()
        return found.compactMap { shelf in
            let games = shelf.games.filter { seen.insert($0.id).inserted }
            return games.isEmpty ? nil : Shelf(title: shelf.title, games: games)
        }
    }

    /// The sale that is on, if one is. During one, Steam's front page is the sale's page and says so in its
    /// description: "The Steam Winter Sale is on now". Only the top of the page is read.
    static func sale() async -> Sale? {
        guard let url = URL(string: "https://store.steampowered.com/?l=english"), let (bytes, response) = try? await URLSession.shared.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        var name: String?, art: URL?, read = 0
        func content(_ line: String) -> String? {
            guard let match = line.range(of: #"content="[^"]*""#, options: .regularExpression) else { return nil }
            return String(line[match].dropFirst(9).dropLast())
        }
        do {
            for try await line in bytes.lines {
                read += 1
                if line.contains(#"name="Description""#), let words = content(line), let match = words.range(of: #"^The .+? is on now"#, options: .regularExpression) {
                    name = String(words[match].dropFirst(4).dropLast(10))
                } else if line.contains(#"property="og:image""#) {
                    art = content(line).flatMap { URL(string: $0.replacingOccurrences(of: "&amp;", with: "&")) }
                }
                if line.contains("</head>") || read > 400 || (name != nil && art != nil) { break }
            }
        } catch { return nil }
        return name.map { Sale(name: $0, art: art) }
    }

    /// The rows of a sale's page: what sells most, what is cut most and what players like most, then one for each kind of game.
    static func saleShelves() async -> [Shelf] {
        let special = ["filter": "topsellers", "specials": "1"]
        async let top = games(await ids(special.merging(["count": "100"]) { $1 }))
        async let byKind = rows(kinds.map { ($0.title, special.merging(["tags": $0.tag]) { $1 }) })
        let best = await top.filter { ($0.discount ?? 0) > 0 }
        let cut = best.enumerated().sorted { ($0.element.discount ?? 0, -$0.offset) > ($1.element.discount ?? 0, -$1.offset) }.map(\.element)
        let made = [
            Shelf(title: "Top Sellers", games: Array(best.prefix(30))),
            Shelf(title: "Deepest Discounts", games: Array(cut.prefix(30))),
            Shelf(title: "Loved by Players", games: best.filter { $0.reviews == "Overwhelmingly Positive" }),
        ]
        // Under the kinds, a game is in the first row it belongs to, and not at all if it is among the top sellers
        // above: otherwise every row opens with the same few big games.
        var seen = Set(made[0].games.map(\.id))
        let kinds = (await byKind).map { shelf in Shelf(title: shelf.title, games: shelf.games.filter { ($0.discount ?? 0) > 0 && seen.insert($0.id).inserted }) }
        return made.filter { !$0.games.isEmpty } + kinds.filter { $0.games.count >= 4 }
    }

    /// What each of these searches turns up, in their order. All are asked at once.
    private static func rows(_ lists: [(title: String, query: [String: String])]) async -> [Shelf] {
        let found = await withTaskGroup(of: (Int, [StoreGame]).self) { group in
            for (index, list) in lists.enumerated() { group.addTask { (index, await games(await ids(list.query))) } }
            return await group.reduce(into: [Int: [StoreGame]]()) { $0[$1.0] = $1.1 }
        }
        return lists.enumerated().map { Shelf(title: $1.title, games: found[$0] ?? []) }
    }

    /// Searches by name. Returns nothing on any failure.
    static func search(_ term: String) async -> [StoreGame] { await games(await ids(["term": term]), filtered: false) }

    /// The app IDs a store search turns up, in its order. It names them only in the addresses of their pictures.
    private static func ids(_ query: [String: String]) async -> [Int] {
        var components = URLComponents(string: "https://store.steampowered.com/search/results/")!
        let fixed = ["start": "0", "count": "30", "category1": "998", "os": "win", "cc": country, "l": "english", "json": "1"]   // 998: games only
        components.queryItems = fixed.merging(query) { $1 }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let json = await json(components.url), let items = json["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let logo = item["logo"] as? String, let match = logo.range(of: #"/apps/(\d+)/"#, options: .regularExpression) else { return nil }
            return Int(logo[match].dropFirst(6).dropLast())
        }
    }

    /// What the store says about each of these, in the same order.
    /// - Parameter filtered: leave out what Steam marks as sexual. Off for a search, where it was asked for by name; games for adults only are always left out.
    static func games(_ ids: [Int], filtered: Bool = true) async -> [StoreGame] {
        guard !ids.isEmpty else { return [] }
        let request: [String: Any] = [
            "ids": ids.map { ["appid": $0] },
            "context": ["language": "english", "country_code": country],
            "data_request": ["include_assets": true, "include_basic_info": true, "include_reviews": true, "include_platforms": true],
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: request) else { return [] }
        var components = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/")!
        components.queryItems = [URLQueryItem(name: "input_json", value: String(decoding: body, as: UTF8.self))]
        guard let response = await json(components.url)?["response"] as? [String: Any], let items = response["store_items"] as? [[String: Any]] else { return [] }
        let found = Dictionary(items.compactMap { game($0, filtered: filtered) }.map { ($0.id, $0) }) { first, _ in first }
        return ids.compactMap { found[$0] }
    }

    private static func game(_ item: [String: Any], filtered: Bool) -> StoreGame? {
        guard let id = item["appid"] as? Int, let name = item["name"] as? String, item["type"] as? Int == 0 else { return nil }
        let platforms = item["platforms"] as? [String: Any]
        guard platforms?["windows"] as? Bool ?? true else { return nil }
        let reviews = (item["reviews"] as? [String: Any])?["summary_filtered"] as? [String: Any]
        // Steam's labels: 1 some nudity or sexual content, 3 adults only, 4 frequent nudity or sexual content. The
        // first is also on big games like GTA, so it counts only for ones few people know.
        let labels = Set(item["content_descriptorids"] as? [Int] ?? [])
        if labels.contains(3) { return nil }
        if filtered, labels.contains(4) || (labels.contains(1) && (reviews?["review_count"] as? Int ?? 0) < 20_000) { return nil }
        let assets = item["assets"] as? [String: Any] ?? [:]
        func picture(_ keys: String...) -> URL? {
            guard let format = assets["asset_url_format"] as? String, let file = keys.lazy.compactMap({ assets[$0] as? String }).first else { return nil }
            return URL(string: "https://shared.steamstatic.com/store_item_assets/" + format.replacingOccurrences(of: "${FILENAME}", with: file))
        }
        let purchase = item["best_purchase_option"] as? [String: Any]
        return StoreGame(id: id, name: name,
                         summary: (item["basic_info"] as? [String: Any])?["short_description"] as? String,
                         isFree: item["is_free"] as? Bool == true, price: purchase?["formatted_final_price"] as? String,
                         originalPrice: (purchase?["discount_pct"] as? Int ?? 0) > 0 ? purchase?["formatted_original_price"] as? String : nil,
                         discount: purchase?["discount_pct"] as? Int,
                         reviews: (reviews?["review_count"] as? Int ?? 0) > 0 ? reviews?["review_score_label"] as? String : nil,
                         poster: picture("library_capsule_2x", "library_capsule", "header"), capsule: picture("main_capsule_2x", "main_capsule", "header"),
                         banner: picture("library_hero", "main_capsule"), mayNotRun: platforms?["steam_deck_compat_category"] as? Int == 1)
    }

    private static func json(_ url: URL?) async -> [String: Any]? {
        guard let url, let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
