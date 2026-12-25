import Foundation

/// A game on the Epic Games account, as far as Port shows it.
struct EpicGame: Codable, Equatable {
    /// What Epic calls it, which is a word for some games and a long number in letters for others.
    let app: String
    let name: String
    let version: String
    /// The folder it is installed in.
    let folder: String
    let summary: String?
    let developer: String?
    let poster: URL?
    let banner: URL?
    let logo: URL?

    var record: StoreRecord { StoreRecord(summary: summary, developer: developer, poster: poster, banner: banner, logo: logo) }
    var id: Int { EpicLibrary.numbers.number(for: app) }
    var owned: OwnedGame { OwnedGame(id: id, name: name, folder: folder, size: 0, poster: poster) }
}

/// A game from Epic Games that is on this Mac.
struct EpicInstall: Equatable {
    let app: String
    let name: String
    let folder: URL
    let version: String
    let size: Int64
    /// The program that starts it, inside its folder.
    let program: String
    /// Its makers let it start without Epic being reached.
    let runsOffline: Bool

    var game: Game {
        Game(id: EpicLibrary.numbers.number(for: app), name: name, folder: folder, sizeOnDisk: size, stateFlags: 4, bytesToDownload: 0, bytesDownloaded: 0)
    }
}

/// What is known about Epic's games without asking Epic: the list as it was last fetched, and the record of what is
/// installed. Both can be read from anywhere.
enum EpicLibrary {
    static let numbers = StoreNumbers(.epic, keptIn: Paths.epic.appendingPathComponent("Numbers.json"))

    // MARK: The account's games

    private static var listFile: URL { Paths.epic.appendingPathComponent("Library.json") }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var list: [EpicGame]?

    static var games: [EpicGame] {
        lock.withLock {
            if let list { return list }
            let saved = (try? Data(contentsOf: listFile)).flatMap { try? JSONDecoder().decode([EpicGame].self, from: $0) } ?? []
            list = saved
            return saved
        }
    }

    static func game(_ id: Int) -> EpicGame? {
        guard let app = numbers.name(for: id) else { return nil }
        return games.first { $0.app == app }
    }

    static func forget() {
        lock.withLock { list = [] }
        try? FileManager.default.removeItem(at: listFile)
    }

    static func keep(_ games: [EpicGame]) {
        lock.withLock { list = games }
        try? FileManager.default.createDirectory(at: Paths.epic, withIntermediateDirectories: true)
        try? JSONEncoder().encode(games).write(to: listFile, options: .atomic)
    }

    /// Reads the list as `legendary list --json` gives it. Nil when it isn't one. Games that come through another
    /// company's app are left out, since Epic has no files of theirs to install.
    static func read(_ data: Data) -> [EpicGame]? {
        guard let entries = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return entries.compactMap { entry -> EpicGame? in
            guard let app = entry["app_name"] as? String, !app.isEmpty, let name = (entry["app_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let build = (entry["asset_infos"] as? [String: Any])?["Windows"] as? [String: Any] else { return nil }
            let about = entry["metadata"] as? [String: Any] ?? [:], extra = about["customAttributes"] as? [String: Any] ?? [:]
            func attribute(_ key: String) -> String? { ((extra[key] as? [String: Any])?["value"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            guard attribute("ThirdPartyManagedApp") == nil, attribute("ThirdPartyManagedProvider") == nil else { return nil }
            func words(_ key: String) -> String? {
                (about[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty || $0 == name ? nil : $0 }
            }
            let pictures = Pictures(about["keyImages"] as? [[String: Any]] ?? [])
            return EpicGame(app: app, name: name, version: build["build_version"] as? String ?? "",
                            folder: folderName(attribute("FolderName") ?? name) ?? folderName(name) ?? app,
                            summary: words("description"), developer: words("developer"),
                            poster: pictures.poster, banner: pictures.banner, logo: pictures.logo)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Just a folder's name, whatever Epic's record says. Nil when nothing is left of it.
    static func folderName(_ name: String) -> String? {
        let unwanted = CharacterSet(charactersIn: "/\\:*?\"<>|™®©").union(.controlCharacters)
        let folder = name.components(separatedBy: unwanted).joined().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return folder.isEmpty ? nil : folder
    }

    /// Epic names each picture after the place it has in its own launcher. One without the usual names still has
    /// pictures, told apart by their shape.
    private struct Pictures {
        var poster, banner, logo: URL?

        init(_ list: [[String: Any]]) {
            typealias Found = (kind: String, url: URL, width: Int, height: Int)
            let all = list.compactMap { image -> Found? in
                guard let kind = image["type"] as? String, let address = image["url"] as? String, let url = URL(string: address), url.scheme == "https" else { return nil }
                return (kind, url, image["width"] as? Int ?? 0, image["height"] as? Int ?? 0)
            }
            func named(_ kinds: String...) -> URL? { kinds.lazy.compactMap { kind in all.first { $0.kind == kind }?.url }.first }
            let shaped = all.filter { !$0.kind.contains("Logo") }
            poster = named("DieselGameBoxTall", "OfferImageTall") ?? shaped.filter { $0.height > $0.width }.max { $0.height < $1.height }?.url
            banner = named("DieselGameBox", "OfferImageWide", "DieselStoreFrontWide") ?? shaped.filter { $0.width > $0.height }.max { $0.width < $1.width }?.url
            logo = named("DieselGameBoxLogo")
        }
    }

    // MARK: What is installed

    private static var installsFile: URL { EpicProgram.config.appendingPathComponent("installed.json") }
    nonisolated(unsafe) private static var remembered: (changed: Date, installs: [EpicInstall])?

    /// Read from the file that `legendary list-installed` prints: the library is looked at every few seconds, and
    /// starting the program takes longer than that. Read again only when it has changed.
    static func installs() -> [EpicInstall] {
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: installsFile.path))?[.modificationDate] as? Date else { return [] }
        if let known = lock.withLock({ remembered }), known.changed == changed { return known.installs }
        guard let data = try? Data(contentsOf: installsFile), let found = readInstalls(data) else { return lock.withLock { remembered?.installs ?? [] } }   // being written right now
        lock.withLock { remembered = (changed, found) }
        return found
    }

    static func install(_ app: String) -> EpicInstall? { installs().first { $0.app == app } }

    /// The file is a table by the games' names, and the command prints a list. Both hold the same records.
    static func readInstalls(_ data: Data) -> [EpicInstall]? {
        let json = try? JSONSerialization.jsonObject(with: data)
        guard let entries = (json as? [String: [String: Any]]).map({ Array($0.values) }) ?? json as? [[String: Any]] else { return nil }
        return entries.compactMap { entry in
            guard entry["is_dlc"] as? Bool != true, let app = entry["app_name"] as? String, !app.isEmpty, let path = entry["install_path"] as? String, path.hasPrefix("/") else { return nil }
            return EpicInstall(app: app, name: entry["title"] as? String ?? app, folder: URL(fileURLWithPath: path, isDirectory: true),
                               version: entry["version"] as? String ?? "", size: (entry["install_size"] as? NSNumber)?.int64Value ?? 0,
                               program: entry["executable"] as? String ?? "", runsOffline: entry["can_run_offline"] as? Bool ?? false)
        }
    }

    /// The installed games whose folder is still there.
    static func scan() -> [Game] {
        installs().filter { FileManager.default.fileExists(atPath: $0.folder.path) }.map(\.game)
    }

    /// The program that starts an installed game, for the icon inside it.
    static func program(of id: Int) -> URL? {
        guard let app = numbers.name(for: id), let install = install(app), !install.program.isEmpty else { return nil }
        return install.folder.appendingPathComponent(install.program.replacingOccurrences(of: "\\", with: "/"))
    }

    // MARK: Games that can't run

    /// Games whose anti-cheat is a Windows driver, which there is no place for here. They start, look for it, and stop.
    private static let needsDriver = ["Fortnite", "VALORANT", "Destiny 2", "Fall Guys", "Dead by Daylight", "Rainbow Six Siege"]

    static func cantRun(_ name: String) -> Bool { needsDriver.contains { name.localizedCaseInsensitiveContains($0) } }

    /// It came with one of these. Some games can be played without it, alone or offline.
    static func hasAntiCheat(in folder: URL) -> Bool {
        ["EasyAntiCheat", "BattlEye"].contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
}

/// What the rest of Port can ask about Epic's games from anywhere.
struct EpicShelf: StoreShelf {
    func installed() -> [Game] { EpicLibrary.scan() }
    func record(of id: Int) -> StoreRecord? { EpicLibrary.game(id)?.record }
    func program(of id: Int) -> URL? { EpicLibrary.program(of: id) }
    func cantRun(_ name: String) -> Bool { EpicLibrary.cantRun(name) }
    var ownFolders: [URL] { [EpicProgram.folder, EpicProgram.config] }
    func stopWork() { EpicProgram.stop() }

    func warning(about game: Game) -> StoreWarning? {
        if cantRun(game.name) { return StoreWarning(title: "This one can't run in Port", detail: "Its anti-cheat is made for Windows alone, and the game stops without it.") }
        guard game.isInstalled, EpicLibrary.hasAntiCheat(in: game.folder) else { return nil }
        return StoreWarning(title: "This one may not run in Port", detail: "It comes with an anti-cheat made for Windows. Playing online likely won't work.")
    }
}
