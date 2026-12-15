import Foundation

/// A game found by searching the Steam store.
struct StoreResult: Identifiable, Decodable, Hashable {
    let id: Int
    let name: String
    let image: URL?
    let runsOnWindows: Bool

    private enum CodingKeys: String, CodingKey { case id, name, image = "tiny_image", platforms }
    private struct Platforms: Decodable { let windows: Bool? }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        image = try? values.decode(URL.self, forKey: .image)
        runsOnWindows = (try? values.decode(Platforms.self, forKey: .platforms))?.windows ?? true
    }
}

enum Store {
    private struct Response: Decodable { let items: [StoreResult] }

    /// Searches the Steam store by name. Returns nothing on any failure; the popover just shows no results.
    static func search(_ term: String) async -> [StoreResult] {
        var components = URLComponents(string: "https://store.steampowered.com/api/storesearch/")!
        components.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "l", value: "english"),
                                 URLQueryItem(name: "cc", value: "US")]
        guard let url = components.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        return response.items.filter(\.runsOnWindows)
    }
}
