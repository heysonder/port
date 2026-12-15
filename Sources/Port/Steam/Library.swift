import Foundation

struct Game: Identifiable, Hashable {
    let id: Int
    let name: String
    let folder: URL
    let sizeOnDisk: Int64
    let stateFlags: Int
    let bytesToDownload: Int64
    let bytesDownloaded: Int64

    /// Steam sets bit 4 once an app is fully installed.
    var isInstalled: Bool { stateFlags & 4 != 0 }
    /// Steam is fetching or applying an update: update required (2), running (256) or started (1024).
    var isUpdating: Bool { stateFlags & (2 | 256 | 1024) != 0 }
    var downloadFraction: Double? {
        guard !isInstalled || isUpdating, bytesToDownload > 0 else { return nil }
        return min(1, Double(bytesDownloaded) / Double(bytesToDownload))
    }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: sizeOnDisk, countStyle: .file) }

    /// Extra arguments Steam hands the game, as if typed into its launch options.
    /// GTA V (Legacy 271590, Enhanced 3240220) starts through BattlEye, whose kernel driver cannot run here, so
    /// the game exits before it draws a window. Rockstar's own switch starts it without: story mode only.
    var launchArguments: [String] { [271590, 3240220].contains(id) ? ["-nobattleye"] : [] }

    /// The install folder as Windows sees it, with a trailing backslash: "C:\Program Files (x86)\Steam\…\".
    var windowsFolder: String? {
        let root = Paths.drive.path
        guard folder.path.hasPrefix(root) else { return nil }
        return "C:" + folder.path.dropFirst(root.count).replacingOccurrences(of: "/", with: "\\") + "\\"
    }
}

/// Reads Steam's own records of what is installed.
enum Library {
    /// Tools and redistributables Steam installs alongside games.
    private static let hidden: Set<Int> = [228980, 1070560, 1391110, 1493710, 1628350, 2180100]

    static func scan() -> [Game] {
        var games: [Int: Game] = [:]
        for library in folders() {
            let apps = library.appendingPathComponent("steamapps")
            let files = (try? FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("appmanifest_") && file.pathExtension == "acf" {
                guard let text = try? String(contentsOf: file, encoding: .utf8),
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
                    let staged = allocatedSize(of: apps.appendingPathComponent("downloading/\(id)"))
                    let estimate = Int64(Double(toDownload) * min(1, Double(staged) / Double(toStage)))
                    downloaded = max(downloaded, estimate)
                }
                games[id] = Game(id: id, name: name,
                                 folder: apps.appendingPathComponent("common").appendingPathComponent(directory),
                                 sizeOnDisk: number("SizeOnDisk"), stateFlags: flags,
                                 bytesToDownload: toDownload, bytesDownloaded: downloaded)
            }
        }
        return games.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
