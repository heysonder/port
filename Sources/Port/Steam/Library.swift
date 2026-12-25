import Foundation

struct Game: Identifiable, Hashable {
    let id: Int
    let name: String
    let folder: URL
    let sizeOnDisk: Int64
    let stateFlags: Int
    let bytesToDownload: Int64
    let bytesDownloaded: Int64

    /// A game that isn't here, for showing its page before it is installed.
    static func notInstalled(_ id: Int, _ name: String) -> Game {
        Game(id: id, name: name, folder: Paths.steam, sizeOnDisk: 0, stateFlags: 0, bytesToDownload: 0, bytesDownloaded: 0)
    }

    /// Steam sets bit 4 once an app is fully installed.
    var isInstalled: Bool { stateFlags & 4 != 0 }
    /// Steam is fetching or applying an update: update required (2), running (256) or started (1024).
    var isUpdating: Bool { stateFlags & (2 | 256 | 1024) != 0 }
    var downloadFraction: Double? {
        guard !isInstalled || isUpdating, bytesToDownload > 0 else { return nil }
        return min(1, Double(bytesDownloaded) / Double(bytesToDownload))
    }
    /// Its download was paused in Port. Steam's own are paused in Steam.
    var isPaused: Bool { store != .steam && stateFlags & 512 != 0 }
    /// What Steam is doing with the game's files, or nil when they are all here.
    var downloadStatus: String? {
        if isPaused { return "Paused" }
        if isInstalled { return isUpdating ? "Update in progress" : nil }
        return downloadFraction.map { "Downloading \(Int($0 * 100))%" } ?? "Waiting to download"
    }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: sizeOnDisk, countStyle: .file) }

    /// Extra arguments Steam hands the game, as if typed into its launch options.
    /// GTA V (Legacy 271590, Enhanced 3240220) starts through BattlEye, whose kernel driver cannot run here, so
    /// the game exits before it draws a window. Rockstar's own switch starts it without: story mode only.
    var launchArguments: [String] { [271590, 3240220].contains(id) ? ["-nobattleye"] : [] }

    /// The game is shown an NVIDIA GPU, so it offers DLSS, which the engine runs on Apple's MetalFX. Some games
    /// start up differently on an NVIDIA GPU, so a game is added here once it has been tried.
    var usesMetalFX: Bool { [1422450, 3240220].contains(id) }   // Deadlock, GTA V Enhanced

    /// The install folder as Windows may see it, each with a trailing backslash: "C:\Program Files (x86)\Steam\…\".
    /// A library on another disk is reached through a drive letter of its own, or through Z:, which is the whole Mac,
    /// so there can be more than one spelling.
    var windowsFolders: [String] {
        let path = folder.path
        return Drives.all.compactMap { drive in
            guard path == drive.root || path.hasPrefix(drive.root == "/" ? "/" : drive.root + "/") else { return nil }
            let rest = drive.root == "/" ? Substring(path) : path.dropFirst(drive.root.count)
            return drive.letter + rest.replacingOccurrences(of: "/", with: "\\") + "\\"
        }
    }
}

/// The cellar's drive letters and the Mac folders they stand for.
enum Drives {
    private static let lock = NSLock()
    private static var cached: (at: Date, drives: [(letter: String, root: String)])?

    /// For a cellar that has just been switched to (`EngineKind`).
    static func forget() { lock.withLock { cached = nil } }

    /// Read from the cellar's `dosdevices`, and again every few seconds: Steam can be given a new library at any time.
    static var all: [(letter: String, root: String)] {
        lock.lock(); defer { lock.unlock() }
        if let cached, Date().timeIntervalSince(cached.at) < 10 { return cached.drives }
        var drives = [(letter: "C:", root: Paths.drive.path)]
        let folder = Paths.cellar.appendingPathComponent("dosdevices")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.count == 2 && name.hasSuffix(":") {
            let root = folder.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL.path
            let letter = name.uppercased()
            if !drives.contains(where: { $0.letter == letter && $0.root == root }) { drives.append((letter, root)) }
        }
        cached = (Date(), drives)
        return drives
    }
}

/// Reads the stores' own records of what is installed: Steam's here, and those of the stores that are connected.
enum Library {
    /// Lists the games that use MetalFX where the engine looks as each one starts.
    static func tellEngineAboutMetalFX(_ games: [Game]) {
        let folders = games.filter(\.usesMetalFX).map { $0.folder.lastPathComponent + "\n" }
        try? folders.joined().write(to: Paths.metalFX, atomically: true, encoding: .utf8)
    }

    /// Tools and redistributables Steam installs alongside games.
    private static let hidden: Set<Int> = [228980, 1070560, 1391110, 1493710, 1628350, 2180100]

    static func scan() -> [Game] {
        var games: [Int: Game] = [:]
        for library in folders() {
            let apps = library.appendingPathComponent("steamapps")
            let files = (try? FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("appmanifest_") && file.pathExtension == "acf" {
                guard let text = manifest(at: file),
                      let id = VDF.value("appid", in: text).flatMap({ Int($0) }), !hidden.contains(id),
                      let name = VDF.value("name", in: text),
                      let directory = VDF.value("installdir", in: text) else { continue }
                let number: (String) -> Int64 = { Int64(VDF.value($0, in: text) ?? "") ?? 0 }
                let flags = Int(number("StateFlags"))
                var downloaded = number("BytesDownloaded")
                // Steam only rewrites the manifest when a download starts, pauses or finishes, so its count goes
                // stale for the whole of a long download. What has landed in the staging folder is current.
                let toDownload = number("BytesToDownload"), toStage = number("BytesToStage")
                if flags & 4 == 0, toDownload > 0, toStage > 0 {
                    let staged = stagedSize(of: apps.appendingPathComponent("downloading/\(id)"))
                    let estimate = Int64(Double(toDownload) * min(1, Double(staged) / Double(toStage)))
                    downloaded = max(downloaded, estimate)
                }
                games[id] = Game(id: id, name: name,
                                 folder: apps.appendingPathComponent("common").appendingPathComponent(directory),
                                 sizeOnDisk: number("SizeOnDisk"), stateFlags: flags,
                                 bytesToDownload: toDownload, bytesDownloaded: downloaded)
            }
        }
        return (games.values + Stores.installed()).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static let remembered = NSLock()
    nonisolated(unsafe) private static var manifests: [String: (changed: Date, size: Int, text: String)] = [:]
    nonisolated(unsafe) private static var staged: [String: (at: Date, bytes: Int64)] = [:]

    /// A game's record as Steam wrote it. The library is looked at every few seconds and the records rarely
    /// change, so one is read again only when its date or size is no longer what it was.
    private static func manifest(at file: URL) -> String? {
        let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        guard let changed = values?.contentModificationDate, let size = values?.fileSize else {
            return try? String(contentsOf: file, encoding: .utf8)
        }
        if let known = remembered.withLock({ manifests[file.path] }), known.changed == changed, known.size == size { return known.text }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        remembered.withLock { manifests[file.path] = (changed, size, text) }
        return text
    }

    /// What has landed of a download. Its folder can hold a hundred thousand files, so it is walked at most every
    /// five seconds: the progress shown moves as often as anyone reads it.
    private static func stagedSize(of folder: URL) -> Int64 {
        if let known = remembered.withLock({ staged[folder.path] }), Date().timeIntervalSince(known.at) < 5 { return known.bytes }
        let bytes = allocatedSize(of: folder)
        remembered.withLock { staged[folder.path] = (Date(), bytes) }
        return bytes
    }

    /// Bytes actually on disk under a folder. Allocated size, so a file Steam has reserved but not yet filled
    /// doesn't count as downloaded.
    private static func allocatedSize(of folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// Steam's main folder plus any extra library folders added from inside Steam.
    private static func folders() -> [URL] {
        var folders = [Paths.steam]
        let index = Paths.steam.appendingPathComponent("steamapps/libraryfolders.vdf")
        if let text = try? String(contentsOf: index, encoding: .utf8) {
            for path in VDF.values("path", in: text) {
                if let url = macURL(windowsPath: path), !folders.contains(url) { folders.append(url) }
            }
        }
        return folders
    }

    /// "D:\\Games\\Steam" → the folder that drive letter maps to inside the cellar.
    private static func macURL(windowsPath: String) -> URL? {
        let path = windowsPath.replacingOccurrences(of: "\\\\", with: "\\")
        guard path.count >= 2, path[path.index(after: path.startIndex)] == ":" else { return nil }
        let drive = path.prefix(2).lowercased()
        let rest = path.dropFirst(2).split(separator: "\\").joined(separator: "/")
        let root = Paths.cellar.appendingPathComponent("dosdevices").appendingPathComponent(drive)
        return root.appendingPathComponent(rest).resolvingSymlinksInPath().standardizedFileURL
    }
}

/// Just enough of Valve's key-value format to read manifests.
enum VDF {
    static func values(_ key: String, in text: String) -> [String] {
        let pattern = "\"\(NSRegularExpression.escapedPattern(for: key))\"\\s+\"((?:[^\"\\\\]|\\\\.)*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    static func value(_ key: String, in text: String) -> String? { values(key, in: text).first }
}
