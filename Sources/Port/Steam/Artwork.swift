import Foundation
import ImageIO

/// Poster art for a game: Steam's own library art when the client has fetched it, otherwise Valve's CDN. For a game from
/// another store, the picture that store names.
enum Artwork {
    private static let libraryNames = ["library_600x900.jpg", "library_capsule.jpg", "header.jpg"]

    static func load(for id: Int) async -> Data? {
        if StoreKind(of: id) != .steam {
            if let kept = try? Data(contentsOf: cacheFile(for: id)) { return kept }
            guard let game = Stores.record(of: id), let poster = game.poster ?? game.banner else { return nil }
            return await fetch(poster, id: id)
        }
        if let url = local(for: id), let data = try? Data(contentsOf: url) {
            // A wide header kept from before Port knew where newer games keep their poster: look for the poster once.
            guard url == cacheFile(for: id), isWide(url), !FileManager.default.fileExists(atPath: noPoster(for: id).path) else { return data }
            if let poster = await storePoster(for: id), let better = await fetch(poster, id: id) { return better }
            try? Data().write(to: noPoster(for: id))
            return data
        }
        if let poster = await storePoster(for: id), let data = await fetch(poster, id: id) { return data }
        for url in cdn(for: id) {
            if let data = await fetch(url, id: id) { return data }
        }
        guard let header = await storeHeader(for: id) else { return nil }
        return await fetch(header, id: id)
    }

    /// A web address for a game's picture, for showing somewhere that fetches it itself (Discord).
    /// The poster, whose title sits in the middle, survives being cropped to a square; the wide header doesn't.
    static func remoteURL(for id: Int) async -> URL? {
        if StoreKind(of: id) != .steam { return Stores.record(of: id).flatMap { $0.poster ?? $0.banner } }
        for url in [poster(for: id)].compactMap({ $0 }) + cdn(for: id) {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            if let (_, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 { return url }
        }
        return await storeHeader(for: id)
    }

    /// Newer games keep their poster in a folder with an unguessable name, on Valve's servers as in Steam's cache here.
    private static func poster(for id: Int) -> URL? {
        let file = ["library_600x900.jpg", "library_capsule.jpg"].lazy.compactMap { inLibraryCache($0, id) }.first
        guard let file else { return nil }
        let folder = file.deletingLastPathComponent().lastPathComponent
        guard folder != String(id) else { return nil }
        return URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/\(folder)/\(file.lastPathComponent)")
    }

    /// The poster that is already on this Mac, if there is one.
    static func cached(for id: Int) -> URL? { local(for: id) }

    private static func local(for id: Int) -> URL? {
        var found: [String: URL] = [:]
        for root in libraryCaches(id) {
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in walker where libraryNames.contains(file.lastPathComponent) && found[file.lastPathComponent] == nil {
                found[file.lastPathComponent] = file
            }
        }
        if let url = libraryNames.lazy.compactMap({ found[$0] }).first { return url }
        let cached = cacheFile(for: id)
        return FileManager.default.fileExists(atPath: cached.path) ? cached : nil
    }

    /// The wide picture and the see-through title Steam shows on a game's page, once its client has fetched them.
    static func banner(for id: Int) -> URL? { StoreKind(of: id) != .steam ? Stores.record(of: id)?.banner : inLibraryCache("library_hero.jpg", id) }
    static func logo(for id: Int) -> URL? { StoreKind(of: id) != .steam ? Stores.record(of: id)?.logo : inLibraryCache("logo.png", id) }

    private static func inLibraryCache(_ name: String, _ id: Int) -> URL? {
        for root in libraryCaches(id) {
            let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            if let file = walker?.lazy.compactMap({ $0 as? URL }).first(where: { $0.lastPathComponent == name }) { return file }
        }
        return nil
    }

    /// Where Steam keeps a game's library art: its own Steam's cache, then, on Iridium 27, the one Iridium 26's Steam
    /// filled over the years, for as long as it is kept. Only ever read.
    private static func libraryCaches(_ id: Int) -> [URL] {
        let steams = EngineKind.active == .iridium26 ? [Paths.steam]
            : [Paths.steam, Paths.cellar(for: .iridium26).appendingPathComponent("drive_c/Program Files (x86)/Steam")]
        return steams.map { $0.appendingPathComponent("appcache/librarycache/\(id)") }
    }

    private static func isWide(_ file: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int else { return false }
        return width > height
    }

    private static func noPoster(for id: Int) -> URL { Paths.artwork.appendingPathComponent("\(id).no-poster") }

    /// The store knows where every game's poster lives, the newer ones in folders with unguessable names.
    private static func storePoster(for id: Int) async -> URL? {
        let query = #"{"ids":[{"appid":\#(id)}],"context":{"language":"english","country_code":"US"},"data_request":{"include_assets":true}}"#
        var parts = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1")
        parts?.queryItems = [URLQueryItem(name: "input_json", value: query)]
        guard let api = parts?.url, let (data, _) = try? await URLSession.shared.data(from: api),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = (json["response"] as? [String: Any])?["store_items"] as? [[String: Any]],
              let assets = items.first?["assets"] as? [String: Any],
              let format = assets["asset_url_format"] as? String,
              let file = (assets["library_capsule_2x"] ?? assets["library_capsule"]) as? String else { return nil }
        return URL(string: "https://shared.steamstatic.com/store_item_assets/" + format.replacingOccurrences(of: "${FILENAME}", with: file))
    }

    private static func cdn(for id: Int) -> [URL] {
        [
            "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/library_600x900.jpg",
            "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/library_600x900.jpg",
            "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/header.jpg",
        ].compactMap(URL.init(string:))
    }

    /// Newer apps serve art from hashed paths, so ask the store where the header image lives.
    private static func storeHeader(for id: Int) async -> URL? {
        guard let api = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(id)&filters=basic"),
              let (data, _) = try? await URLSession.shared.data(from: api),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = json[String(id)] as? [String: Any],
              let details = entry["data"] as? [String: Any],
              let header = details["header_image"] as? String else { return nil }
        return URL(string: header)
    }

    private static func fetch(_ url: URL, id: Int) async -> Data? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1024 else { return nil }
        try? data.write(to: cacheFile(for: id))
        return data
    }

    private static func cacheFile(for id: Int) -> URL { Paths.artwork.appendingPathComponent("\(id).jpg") }
}
