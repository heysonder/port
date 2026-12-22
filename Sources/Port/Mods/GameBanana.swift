import Foundation

/// A press of "1-Click Install" on GameBanana, the site most mods come from. The page opens a link made for the game's
/// mod manager, "deadlock-mod-manager:https://gamebanana.com/mmdl/<file>,Mod,<mod>", and Port answers to that name.
///
/// Any web page can open such a link, so only the two numbers are taken from it, and the file only ever comes from GameBanana.
struct ModLink: Equatable, Sendable {
    /// Steam's number for the game the link is for.
    let game: Int
    let file: Int
    let mod: Int?

    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), let rules = ModGames.rules(forLink: scheme) else { return nil }
        let pattern = #"^[a-z0-9.+-]+:(?://)?https:/{0,2}gamebanana\.com/mmdl/([0-9]{1,12})(?:,mod,([0-9]{1,12}))?/?$"#
        let text = (url.absoluteString.removingPercentEncoding ?? url.absoluteString).lowercased()
        guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let file = Range(match.range(at: 1), in: text).flatMap({ Int(text[$0]) }) else { return nil }
        game = rules.game
        self.file = file
        mod = Range(match.range(at: 2), in: text).flatMap { Int(text[$0]) }
    }
}

enum GameBanana {
    /// A mod that has arrived, in a folder of its own that is to be deleted afterwards.
    struct Download: Sendable {
        let file: URL
        /// The name on its page, if GameBanana said.
        let name: String?
        func cleanUp() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    static func fetch(_ link: ModLink, progress: @escaping @Sendable (Double) -> Void) async throws -> Download {
        async let name = name(of: link)
        let (arrived, response) = try await download(URL(string: "https://gamebanana.com/mmdl/\(link.file)")!, progress)
        let folder = arrived.deletingLastPathComponent()
        let host = response.url?.host?.lowercased() ?? ""
        // For a file that has been taken down it sends a page saying so, sometimes as if all were well.
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType != "text/html", response.url?.scheme == "https", host == "gamebanana.com" || host.hasSuffix(".gamebanana.com") else {
            try? FileManager.default.removeItem(at: folder)
            throw ModProblem("GameBanana didn’t have that file. Download it from the mod’s page and drop it here instead.")
        }
        let file = folder.appendingPathComponent(((response.suggestedFilename ?? "mod") as NSString).lastPathComponent)
        if file != arrived { try FileManager.default.moveItem(at: arrived, to: file) }
        return Download(file: file, name: await name)
    }

    /// Only for show, so a mod whose name can't be had is still added.
    private static func name(of link: ModLink) async -> String? {
        guard let mod = link.mod, let url = URL(string: "https://gamebanana.com/apiv11/Mod/\(mod)?_csvProperties=_sName"),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              let found = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let name = found["_sName"] as? String else { return nil }
        let line = name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : String(line.prefix(120))
    }

    private static func download(_ url: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        let folder = Paths.scratch.appendingPathComponent("mod-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let place = folder.appendingPathComponent("arriving")
        nonisolated(unsafe) var watch: NSKeyValueObservation?
        defer { watch?.invalidate() }
        do {
            return try await withCheckedThrowingContinuation { continuation in
                let task = URLSession.shared.downloadTask(with: url) { file, response, error in
                    guard let file, let response else { return continuation.resume(throwing: error ?? URLError(.badServerResponse)) }
                    // The file is gone once this returns, so it is moved here.
                    do { try FileManager.default.moveItem(at: file, to: place); continuation.resume(returning: (place, response)) } catch { continuation.resume(throwing: error) }
                }
                watch = task.progress.observe(\.fractionCompleted) { found, _ in progress(found.fractionCompleted) }
                task.resume()
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
