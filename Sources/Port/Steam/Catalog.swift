import Foundation

/// A game on the signed-in account that could be installed.
struct OwnedGame: Identifiable, Hashable {
    let id: Int
    let name: String
    /// The folder Steam installs it in, under steamapps/common.
    let folder: String
    /// Room it takes once installed; 0 when Steam doesn't say.
    let size: Int64
    let poster: URL?

    var sizeLabel: String? { size > 0 ? ByteCountFormatter.string(fromByteCount: size, countStyle: .file) : nil }
}

extension OwnedGame {
    /// A game that is on the account though Steam has nothing cached about it: named after its store page, in a folder
    /// of that name. Steam keeps a game in the folder its record names.
    init?(licensed game: StoreGame) {
        let unwanted = CharacterSet(charactersIn: "/\\:*?\"<>|™®©").union(.controlCharacters)
        let folder = game.name.components(separatedBy: unwanted).joined().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard !folder.isEmpty else { return nil }
        self.init(id: game.id, name: game.name, folder: folder, size: 0, poster: game.poster)
    }
}

/// What Steam has cached about the account: which apps it may use, and what each one is.
struct Catalog {
    var licensed: Set<Int> = []
    var games: [OwnedGame] = []

    static func load() -> Catalog {
        let licensed = (try? Data(contentsOf: Paths.steam.appendingPathComponent("appcache/packageinfo.vdf"))).map(licenses) ?? []
        let folder = Paths.steam.appendingPathComponent("appcache/appinfo")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var games: [Int: OwnedGame] = [:]
        for file in files where file.pathExtension == "vdf" {
            guard let data = try? Data(contentsOf: file) else { continue }
            for (id, info) in apps(in: data) where licensed.contains(id) {
                if let game = game(id, info) { games[id] = game }
            }
        }
        return Catalog(licensed: licensed, games: games.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    /// Everything Steam has cached about one app.
    static func info(for id: Int) -> BinaryVDF.Table? {
        let folder = Paths.steam.appendingPathComponent("appcache/appinfo")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "vdf" {
            guard let data = try? Data(contentsOf: file) else { continue }
            if let found = apps(in: data).first(where: { $0.0 == id }) { return found.1 }
        }
        return nil
    }

    private static func game(_ id: Int, _ info: BinaryVDF.Table) -> OwnedGame? {
        // A tool with something to start counts too: a benchmark that a studio gives away is filed as one. The ones
        // with nothing to start are parts that Steam installs for games.
        guard let common = info.table("common"), let type = common.string("type")?.lowercased(),
              type == "game" || type == "tool" && !(info.table("config")?.table("launch")?.values.isEmpty ?? true),
              let name = common.string("name")?.trimmingCharacters(in: .whitespaces), !name.isEmpty,
              common.string("oslist")?.contains("windows") ?? true,
              // It becomes a folder name, so it has to be just that.
              let folder = info.table("config")?.string("installdir"), !folder.isEmpty, folder != ".", folder != "..",
              folder.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:\"").union(.controlCharacters)) == nil else { return nil }
        var size: Int64 = 0
        for case let depot as BinaryVDF.Table in (info.table("depots")?.values ?? [:]).values {
            let config = depot.table("config")
            guard depot.values["dlcappid"] == nil, depot.values["depotfromapp"] == nil, config?.string("optional") != "1",
                  config?.string("oslist").map({ $0.isEmpty || $0.contains("windows") }) ?? true,
                  config?.string("language").map({ $0.isEmpty || $0 == "english" }) ?? true else { continue }
            size += depot.table("manifests")?.table("public")?.number("size") ?? 0
        }
        let image = common.table("library_assets_full")?.table("library_capsule")?.table("image")?.string("english") ?? "library_600x900.jpg"
        return OwnedGame(id: id, name: name, folder: folder, size: size,
                         poster: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/\(image)"))
    }

    // MARK: Steam's cache files

    /// packageinfo.vdf: every package on the account, each listing the apps it covers.
    private static func licenses(_ data: Data) -> Set<Int> {
        var reader = BinaryVDF(data), found = Set<Int>()
        reader.skip(8)
        while let package = reader.int(), package != UInt32.max {
            reader.skip(20 + 4 + 8)   // a checksum, a change number and a token
            guard let table = reader.table() else { break }
            for case let entry as BinaryVDF.Table in table.values.values {
                for id in entry.table("appids")?.values.values ?? [:].values { if let id = id as? Int64 { found.insert(Int(id)) } }
            }
        }
        return found
    }

    /// appinfo_XX.vdf: apps one after another, each with its own list of key names.
    private static func apps(in data: Data) -> [(Int, BinaryVDF.Table)] {
        var reader = BinaryVDF(data), found: [(Int, BinaryVDF.Table)] = []
        guard let magic = reader.int(), magic == 0x0756_442A else { return [] }
        reader.skip(16)
        while let entrySize = reader.int(), let count = reader.int(), let namesSize = reader.int(), let size = reader.int() {
            reader.skip(8)
            let entry = reader.offset, names = entry + Int(entrySize), body = names + Int(namesSize), end = body + Int(size)
            guard entrySize >= 4, size > 20, end <= data.count, let id = reader.int() else { break }
            reader.offset = names
            reader.keys = (0..<min(Int(count), Int(namesSize))).compactMap { _ in reader.offset < body ? reader.string() : nil }
            reader.offset = body + 20
            if let info = reader.table()?.table("appinfo") { found.append((Int(id), info)) }
            reader.offset = end
        }
        return found
    }
}

/// Valve's key-value format in its binary form. Anything that doesn't add up reads as nil.
struct BinaryVDF {
    struct Table {
        var values: [String: Any] = [:]
        func table(_ key: String) -> Table? { values[key] as? Table }
        func string(_ key: String) -> String? { values[key] as? String ?? (values[key] as? Int64).map { String($0) } }
        func number(_ key: String) -> Int64? { values[key] as? Int64 ?? (values[key] as? String).flatMap { Int64($0) } }
    }

    private let bytes: [UInt8]
    var offset = 0
    /// When set, keys are numbers that point into this list instead of text.
    var keys: [String]?

    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func skip(_ count: Int) { offset += count }

    mutating func int() -> UInt32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        defer { offset += 4 }
        return (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
    }

    mutating func string() -> String? {
        guard offset < bytes.count, let end = bytes[offset...].firstIndex(of: 0) else { return nil }
        defer { offset = end + 1 }
        return String(decoding: bytes[offset..<end], as: UTF8.self)
    }

    mutating func table(depth: Int = 0) -> Table? {
        guard depth < 32 else { return nil }
        var result = Table()
        while offset < bytes.count {
            let type = bytes[offset]
            offset += 1
            if type == 8 { return result }
            let name: String
            if let keys {
                guard let index = int(), Int(index) < keys.count else { return nil }
                name = keys[Int(index)]
            } else {
                guard let text = string() else { return nil }
                name = text
            }
            switch type {
            case 0: guard let inner = table(depth: depth + 1) else { return nil }; result.values[name] = inner
            case 1: guard let text = string() else { return nil }; result.values[name] = text
            case 2, 3, 4, 6: guard let number = int() else { return nil }; result.values[name] = Int64(number)
            case 7, 10: guard let low = int(), let high = int() else { return nil }; result.values[name] = Int64(bitPattern: UInt64(high) << 32 | UInt64(low))
            default: return nil
            }
        }
        return nil
    }
}
