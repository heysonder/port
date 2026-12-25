import Foundation

enum BattleNetProblem: LocalizedError {
    case offline, damaged, notInstalled, notFound, unfinished, closed

    var errorDescription: String? {
        switch self {
        case .offline: "Blizzard's site can't be reached right now."
        case .damaged: "What came from Blizzard's site isn't its installer. Try again later."
        case .notInstalled: "Battle.net isn't installed on \(EngineKind.active.title). Set it up in Settings, under Accounts."
        case .unfinished: "The installer closed before Battle.net was installed."
        case .closed: "Battle.net was closed before you signed in."
        case .notFound: "Battle.net has no record of it. Open Battle.net to see what it needs."
        }
    }
}

/// Battle.net itself: Blizzard's own launcher for Windows, in the cellar of the engine in use. Its games can't be
/// installed or started without it. Port fetches the installer from Blizzard, unchanged, and passes nothing on.
enum BattleNetProgram {
    private static let address = URL(string: "https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe")!
    private static let installPath = "C:\\Program Files (x86)\\Battle.net"

    static var folder: URL { Paths.drive.appendingPathComponent("Program Files (x86)/Battle.net", isDirectory: true) }
    /// Its helper, which downloads the games and keeps the record of them.
    static var agent: URL { Paths.drive.appendingPathComponent("ProgramData/Battle.net/Agent", isDirectory: true) }
    private static var file: URL { folder.appendingPathComponent("Battle.net.exe") }

    static var isHere: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// How its processes are told from the rest. It takes a while before it hears what it is asked to start: only once
    /// its window, which is a browser, has something in it.
    static let processes = StoreProgram(
        folders: ["c:\\program files (x86)\\battle.net\\", "c:\\programdata\\battle.net\\"], main: "battle.net.exe",
        isReady: { $0.contains { $0.command.contains("--type=renderer") } })

    // MARK: Running it

    /// - The switches are for the browser its window is made of, which draws in software here. `--in-process-gpu`: a
    ///   browser with a drawing process of its own leaves the window blank, though the page has loaded. The rest keep it
    ///   from trying OpenGL and Vulkan first, which it can't start here, and with which the page mostly never finished
    ///   loading. Iridium 26 gets only the first, as builds of Wine made for Battle.net do, and is untried.
    /// - WINE_SIMULATE_WRITECOPY has Wine answer as Windows does about memory that is copied when written to, which that
    ///   browser checks, and ends every page if it is wrong (Iridium 27's patch 0142; Iridium 26 has it from CrossOver).
    private static func start(_ arguments: [String]) -> StoreLaunch {
        StoreLaunch(program: file, directory: folder, first: switches + arguments,
                    takesArguments: false, environment: ["WINE_SIMULATE_WRITECOPY": "1"], overrides: overrides, log: "battlenet.log")
    }

    private static var switches: [String] {
        ["--in-process-gpu"] + (EngineKind.active == .iridium27 ? ["--disable-gpu", "--disable-gpu-compositing", "--disable-software-rasterizer"] : [])
    }

    /// Windows' location service isn't there; Battle.net has trouble with Wine's stand-in for it, and none without.
    /// It draws in software through a Vulkan loader of its own, as Steam's browser does, and crashes with Wine's. A game
    /// it starts, which has none of its own, gets Wine's. Iridium 26 names Wine's in its environment, for every program.
    private static var overrides: String { EngineKind.active == .iridium27 ? "locationapi=d;vulkan-1=n,b" : "locationapi=d" }

    /// With its window. One that is running already brings that up.
    @MainActor static func opening() throws -> StoreLaunch {
        guard isHere else { throw BattleNetProblem.notInstalled }
        var launch = start([])
        launch.environment.merge(BattleNetLinks.environment()) { $1 }
        return launch
    }

    /// Has it start a game. For one whose word isn't known, it is shown the game instead, as the game's own launcher
    /// would do, and Play is pressed there.
    static func launch(_ install: BattleNetInstall) throws -> StoreLaunch {
        guard isHere else { throw BattleNetProblem.notInstalled }
        if let product = install.product { return start(["--exec=launch \(product.launch)"]) }
        return start(["--game=\(install.uid)", "--gamepath=\(install.path)", "--productcode=\(install.uid)"])
    }

    /// Blizzard's own uninstaller, which also takes the game off Battle.net's list.
    static func removal(of install: BattleNetInstall) throws -> StoreLaunch {
        let program = agent.appendingPathComponent("Blizzard Uninstaller.exe")
        guard FileManager.default.fileExists(atPath: program.path) else { throw BattleNetProblem.notFound }
        return StoreLaunch(program: program, directory: agent, first: ["--lang=\(language)", "--uid=\(install.uid)", "--displayname=\(install.name)"],
                           takesArguments: false, log: "battlenet.log")
    }

    // MARK: Installing it

    /// There is always just the newest, so there is no checksum to hold it against. It comes over a secure connection
    /// from Blizzard's own server, and has to be a Windows program with Blizzard's name in it. The signature itself isn't checked.
    static func fetch() async throws -> StoreLaunch {
        let (arrived, response): (URL, URLResponse)
        do { (arrived, response) = try await URLSession.shared.download(from: address) } catch { throw BattleNetProblem.offline }
        let files = FileManager.default
        defer { try? files.removeItem(at: arrived) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw BattleNetProblem.offline }
        guard response.url?.scheme == "https", response.url?.host?.hasSuffix(".battle.net") == true, looksRight(arrived) else { throw BattleNetProblem.damaged }
        let setup = Paths.scratch.appendingPathComponent("Battle.net-Setup.exe")
        try? files.removeItem(at: setup)
        try files.moveItem(at: arrived, to: setup)
        // The window it opens is Blizzard's. Told where to go and in which language, it has nothing left to ask.
        return StoreLaunch(program: setup, directory: Paths.scratch, first: ["--lang=\(language)", "--installpath=\(installPath)"], takesArguments: false,
                           environment: ["WINE_SIMULATE_WRITECOPY": "1"], overrides: overrides, log: "battlenet.log")
    }

    static func looksRight(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return data.count > 1_000_000 && data.prefix(2) == Data("MZ".utf8) && data.range(of: Data("Blizzard Entertainment, Inc.".utf8)) != nil
    }

    static func isInstalling(_ snapshot: Engine.Snapshot) -> Bool { !installers(in: snapshot).isEmpty }
    private static func installers(in snapshot: Engine.Snapshot) -> [Int32] {
        snapshot.programs.filter { Engine.Snapshot.program(of: $0.command).hasSuffix("\\battle.net-setup.exe") }.map(\.pid)
    }

    /// The installer opens Battle.net itself, without what Port starts it with. That one makes way.
    static func finishInstalling() async throws {
        try await waitForInstaller()
        await Task.detached { processes.stop(); prepareSettings() }.value
    }

    /// Done once the installer has opened Battle.net, or has ended with Battle.net in place. It hands over to other
    /// programs of its own on the way, so it counts as gone only after there has been nothing of it for a while.
    private static func waitForInstaller() async throws {
        var quiet = 0
        while true {
            try await Task.sleep(for: .seconds(2))
            let snapshot = await Task.detached { Engine.snapshot() }.value
            if isHere, processes.isReady(in: snapshot) {
                try await Task.sleep(for: .seconds(5))   // it is still writing its first settings
                return
            }
            let isWorking = isInstalling(snapshot) || !processes.processes(in: snapshot).isEmpty
            quiet = isWorking ? 0 : quiet + 1
            guard quiet >= 10 else { continue }
            if isHere { return }
            throw BattleNetProblem.unfinished
        }
    }

    /// Ends all of it, with an installer that was called off.
    static func stop() {
        installers(in: Engine.snapshot()).forEach { kill($0, SIGTERM) }
        processes.stop()
    }

    /// The languages Battle.net has, by their names there.
    private static var language: String {
        let language = Locale.current.language, code = language.languageCode?.identifier ?? "en"
        switch code {
        case "es": return language.region?.identifier == "ES" ? "esES" : "esMX"
        case "zh": return "zhTW"
        default: return ["de": "deDE", "fr": "frFR", "it": "itIT", "ja": "jaJP", "ko": "koKR", "pl": "plPL", "pt": "ptBR", "ru": "ruRU"][code] ?? "enUS"
        }
    }

    // MARK: Its settings

    /// The folders of the people in the cellar. The engine names them, and one can be a link to another.
    static var users: [URL] {
        let users = Paths.drive.appendingPathComponent("users")
        return ((try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? [])
            .filter { $0.lastPathComponent != "Public" && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true }
    }

    private static var settings: [URL] { users.map { $0.appendingPathComponent("AppData/Roaming/Battle.net/Battle.net.config") } }

    /// Turns off its "Use browser hardware acceleration": drawn by the GPU, its window can stay black. Once, before it is
    /// first opened, and while it isn't running; after that the setting is the person's.
    static func prepareSettings() {
        for file in settings {
            let old = try? Data(contentsOf: file)
            guard let new = prepared(old) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? new.write(to: file, options: .atomic)
        }
    }

    /// Nil when the file holds something that can't be read, which is then left alone.
    static func prepared(_ old: Data?) -> Data? {
        var all: [String: Any] = [:]
        if let old, !old.isEmpty {
            guard let read = (try? JSONSerialization.jsonObject(with: old)) as? [String: Any] else { return nil }
            all = read
        }
        var client = all["Client"] as? [String: Any] ?? [:]
        client["HardwareAcceleration"] = "false"
        all["Client"] = client
        return try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys])
    }
}
