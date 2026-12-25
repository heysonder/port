import Foundation

/// What Port takes up on this Mac, beside everything else on it.
struct Storage: Equatable {
    struct Part: Identifiable, Equatable {
        enum Kind { case game, steam, windows, saves, shaders, engine, backups, other }
        let name: String
        let detail: String
        let kind: Kind
        let bytes: Int64
        let folder: URL
        /// The game's number, for its icon and artwork.
        var game: Int? = nil
        var id: String { name + folder.path }
    }

    let disk: String
    let total: Int64
    let free: Int64
    /// Largest first.
    let parts: [Part]

    var port: Int64 { parts.reduce(0) { $0 + $1.bytes } }
    var rest: Int64 { max(0, total - free - port) }

    /// Counts what is on disk. Takes a moment, so not on the main thread.
    static func measure() -> Storage? {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let volume = try? Paths.home.resourceValues(forKeys: keys), let total = volume.volumeTotalCapacity,
              let free = volume.volumeAvailableCapacityForImportantUsage else { return nil }
        var parts = Library.scan().map { Part(name: $0.name, detail: "Game", kind: .game, bytes: size($0.folder), folder: $0.folder, game: $0.id) }
        func add(_ name: String, _ detail: String, _ kind: Part.Kind, _ folder: URL, _ bytes: Int64) {
            if bytes > 1_000_000 { parts.append(Part(name: name, detail: detail, kind: kind, bytes: bytes, folder: folder)) }
        }
        let common = Paths.steam.appendingPathComponent("steamapps/common")
        let inSteam = parts.filter { $0.folder.path.hasPrefix(Paths.steam.path) }.reduce(0) { $0 + $1.bytes }
        let steam = size(Paths.steam), users = Paths.drive.appendingPathComponent("users"), saves = size(users)
        add("Steam", "Port's own Steam, and downloads under way", .steam, FileManager.default.fileExists(atPath: common.path) ? Paths.steam : Paths.drive, steam - inSteam)
        add("Saves and game data", "What games keep in the Windows user folder", .saves, users, saves)
        let otherGames = parts.filter { $0.kind == .game && $0.folder.path.hasPrefix(Paths.cellar.path + "/") && !$0.folder.path.hasPrefix(Paths.steam.path) }.reduce(0) { $0 + $1.bytes }
        add("Windows files", "The rest of the C: drive", .windows, Paths.drive, size(Paths.cellar) - steam - saves - otherGames)
        add("Engine", "Iridium, which runs the games", .engine, Paths.engine, size(Paths.engine))
        if let caches = Paths.dockNames?.deletingLastPathComponent() {
            let shaders = ["d3dm", "sh.cmf.port.engine"].map(caches.appendingPathComponent)
            add("Shaders", "Graphics code built for your Mac, so games don't build it again", .shaders, shaders[0], shaders.reduce(0) { $0 + size($1) })
        }
        let backups = Paths.engineBackups
        add("Backups", "Earlier versions of Port and its engine", .backups, backups, size(backups, onlyItsOwn: true))
        add("Port", "The app, its pictures and its logs", .other, Bundle.main.bundleURL, size(Bundle.main.bundleURL) + size(Paths.pictures) + size(Paths.logs) + Stores.ownFolders.reduce(0) { $0 + size($1) })
        return Storage(disk: volume.volumeName ?? "This Mac", total: Int64(total), free: free, parts: parts.sorted { $0.bytes > $1.bytes })
    }

    /// - Parameter onlyItsOwn: leaves out what a file shares with the one it was copied from, as macOS copies do,
    ///   since deleting it wouldn't free that.
    private static func size(_ folder: URL, onlyItsOwn: Bool = false) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += onlyItsOwn ? privateSize(file) : Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    private static func privateSize(_ file: URL) -> Int64 {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)
        var answer = [UInt8](repeating: 0, count: 16)   // its length, then the size
        guard getattrlist(file.path, &list, &answer, answer.count, UInt32(FSOPT_ATTR_CMN_EXTENDED)) == 0 else { return 0 }
        return answer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
    }
}
