import Foundation

/// Deadlock's `gameinfo.gi`, for the one part of it that mods need: the list of folders the game looks in.
///
/// Port only ever adds lines, each marked as its own, so that taking them out again gives back Valve's file to the
/// byte. Lines somebody else added are left alone. Worked on as bytes, since Valve's line endings have to survive.
struct GameInfo {
    private let file: URL
    private var lines: [Data]

    private static let mark = "// added by Port, for mods"

    init(_ citadel: URL) throws {
        file = citadel.appendingPathComponent("gameinfo.gi")
        guard let data = try? Data(contentsOf: file) else { throw ModProblem("Port couldn’t read Deadlock’s gameinfo.gi. In Steam, verify the game’s files, then try again.") }
        lines = data.split(separator: 0x0A, omittingEmptySubsequences: false).map { Data($0) }
    }

    func save() throws {
        try Data(lines.joined(separator: [0x0A])).write(to: file, options: .atomic)
    }

    var listsAddons: Bool {
        searchPaths?.contains { index in entry(index).map { $0.key == "game" && $0.path == "citadel/addons" } ?? false } ?? false
    }

    /// The file with the addons folder in the list, or nil if it is there already.
    func listingAddons() throws -> GameInfo? {
        guard let paths = searchPaths else { throw Self.unfamiliar }
        let entries = paths.compactMap { index in entry(index).map { (index: index, key: $0.key, path: $0.path) } }
        if listsAddons { return nil }
        guard let citadel = entries.first(where: { $0.key == "game" && $0.path == "citadel" }) else { throw Self.unfamiliar }
        let core = entries.first { $0.key == "game" && $0.path == "core" }

        // The first folder in the list is also where the game writes, unless "Mod" and "Write" say otherwise. Those have
        // to go on naming citadel once addons is in front of it.
        var new = self
        func insert(_ wanted: [(String, String)], before index: Int) {
            let ending = lines[index].last == 0x0D ? "\r" : "", indent = String(decoding: lines[index].prefix { $0 == 0x20 || $0 == 0x09 }, as: UTF8.self)
            new.lines.insert(contentsOf: wanted.map { Data("\(indent)\($0.0)\t\t\t\t\($0.1)\t\t\(Self.mark)\(ending)".utf8) }, at: index)
        }
        func absent(_ keys: [String], _ path: String) -> [(String, String)] {
            keys.filter { key in !entries.contains { $0.key == key.lowercased() && $0.path == path } }.map { ($0, path) }
        }
        if let core, core.index > citadel.index { insert(absent(["Mod", "Write"], "core"), before: core.index) }   // the later one first, so the other's place holds
        insert([("Game", "citadel/addons")] + absent(["Mod", "Write"], "citadel"), before: citadel.index)
        return new
    }

    /// The file without the lines Port added, or nil if it has none.
    func withoutAddons() -> GameInfo? {
        var new = self
        let mark = Data(Self.mark.utf8)
        new.lines.removeAll { $0.range(of: mark) != nil }
        return new.lines.count == lines.count ? nil : new
    }

    private static let unfamiliar = ModProblem("Deadlock’s gameinfo.gi isn’t laid out the way Port knows, so Port left it alone. An update of the game may have changed how it takes mods.")

    /// A line's words, without its comment or quotes.
    private func words(_ index: Int) -> [String] {
        let text = String(decoding: lines[index], as: UTF8.self)
        let code = text.range(of: "//").map { text[..<$0.lowerBound] } ?? text[...]
        return code.split(whereSeparator: \.isWhitespace).map { $0.replacingOccurrences(of: "\"", with: "") }
    }

    private func entry(_ index: Int) -> (key: String, path: String)? {
        let words = self.words(index)
        guard words.count == 2 else { return nil }
        return (words[0].lowercased(), words[1].lowercased().replacingOccurrences(of: "\\", with: "/"))
    }

    /// The lines between the braces after "SearchPaths".
    private var searchPaths: Range<Int>? {
        guard let title = lines.indices.first(where: { words($0).map { $0.lowercased() } == ["searchpaths"] }),
              let open = lines.indices.first(where: { $0 > title && !words($0).isEmpty }), words(open) == ["{"],
              let close = lines.indices.first(where: { $0 > open && words($0).first == "}" }) else { return nil }
        return open + 1..<close
    }
}
