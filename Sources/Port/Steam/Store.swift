import Foundation

/// A game as the Steam store lists it.
struct StoreGame: Identifiable, Hashable {
    let id: Int
    let name: String
    let summary: String?
    let isFree: Bool
    /// Ready to show, such as "$19.99". Nil when it is free or can't be bought yet.
    let price: String?
    let discount: Int?
    /// Steam's words for its reviews, such as "Very Positive".
    let reviews: String?
    let poster: URL?
    /// A wide picture with the title on it.
    let capsule: URL?
    let banner: URL?
    /// Steam has found that it doesn't work on the Steam Deck, which translates Windows games much as Port does.
    let mayNotRun: Bool

    var storePage: URL? { URL(string: "https://store.steampowered.com/app/\(id)") }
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
        ("On Sale", ["filter": "topsellers", "specials": "1"]),
        ("New and Noteworthy", ["filter": "popularnew", "sort_by": "Released_DESC"]),
        ("Free to Play", ["filter": "topsellers", "maxprice": "free"]),
        ("Play Together", ["filter": "topsellers", "tags": "1685"]),
    ]

    private static var country: String { Locale.current.region?.identifier ?? "US" }

    /// The rows of the Discover page. A game appears only in the first one it belongs to.
    static func shelves() async -> [Shelf] {
        let found = await withTaskGroup(of: (Int, [StoreGame]).self) { group in
            for (index, list) in lists.enumerated() { group.addTask { (index, await games(await ids(list.query))) } }
            return await group.reduce(into: [Int: [StoreGame]]()) { $0[$1.0] = $1.1 }
        }
        var seen = Set<Int>()
        return lists.enumerated().compactMap { index, list in
            let games = (found[index] ?? []).filter { seen.insert($0.id).inserted }
            return games.isEmpty ? nil : Shelf(title: list.title, games: games)
        }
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
