import Foundation

/// Poster art for a game: Steam's own library art when the client has fetched it, otherwise Valve's CDN.
enum Artwork {
    private static let libraryNames = ["library_600x900.jpg", "library_capsule.jpg", "header.jpg"]

    static func load(for id: Int) async -> Data? {
        if let url = local(for: id), let data = try? Data(contentsOf: url) { return data }
        for url in cdn(for: id) {
            if let data = await fetch(url, id: id) { return data }
        }
        guard let header = await storeHeader(for: id) else { return nil }
        return await fetch(header, id: id)
    }

    /// A web address for a game's picture, for showing somewhere that fetches it itself (Discord).
    static func remoteURL(for id: Int) async -> URL? {
        for url in cdn(for: id) {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            if let (_, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 { return url }
        }
        return await storeHeader(for: id)
    }

    private static func local(for id: Int) -> URL? {
        let root = Paths.steam.appendingPathComponent("appcache/librarycache/\(id)")
        var found: [String: URL] = [:]
        if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let file as URL in walker where libraryNames.contains(file.lastPathComponent) {
                found[file.lastPathComponent] = file
            }
        }
        if let url = libraryNames.lazy.compactMap({ found[$0] }).first { return url }
        let cached = cacheFile(for: id)
        return FileManager.default.fileExists(atPath: cached.path) ? cached : nil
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
