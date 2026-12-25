import AppKit

/// Takes Port off the Mac, with everything it put there. Dragging the app to the Trash can't do this: macOS runs
/// nothing of an app that is thrown away.
enum Uninstall {
    /// One thing that goes, as the progress bar names it.
    struct Step {
        let title: String
        let places: [URL]
    }

    /// Port's own name for itself, and the names its engine's programs go by. macOS files caches and preferences
    /// under these.
    private static let identities = ["sh.cmf.port", "sh.cmf.port.engine", "sh.cmf.port.wine"]

    /// A copy that is being rehearsed in another folder (`PORT_HOME`) has nothing outside it to itself.
    private static var isRehearsal: Bool { ProcessInfo.processInfo.environment["PORT_HOME"] != nil }

    /// Steam, the games and what they saved, which can be kept: both cellars, and the folders of the other
    /// stores.
    static var games: [URL] { EngineKind.allCases.map { Paths.cellar(for: $0) } + StoreKind.allCases.compactMap(\.folder) }

    /// Everything that goes, in the order it goes. With `keepingGames`, those stay.
    static func steps(keepingGames: Bool) -> [Step] {
        let files = FileManager.default
        let library = files.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let caches = isRehearsal ? nil : Paths.dockNames?.deletingLastPathComponent()
        let inside = (try? files.contentsOfDirectory(at: Paths.home, includingPropertiesForKeys: nil)) ?? []
        // Both engines and both cellars, whichever is in use. Iridium 27 only from Port's own folder: one that the
        // defaults point at elsewhere is a developer's, and stays.
        let engines = [Paths.installedEngine, Paths.engineBackups] + [Paths.iridium27Engine].filter { $0.deletingLastPathComponent().standardizedFileURL == Paths.home.standardizedFileURL }

        var shortcuts: [URL] = [], engine = engines, own: [URL] = [Paths.scratch]
        if !isRehearsal { shortcuts = GameShortcuts.existing() }   // the apps Port made; the folder goes only if that empties it
        // The system's own cache folder for this user: shaders built for this Mac, and the engine under each game's name.
        if let caches { engine += (["port-dock-names", "d3dm"] + identities.dropFirst()).map(caches.appendingPathComponent) }
        own += inside.filter { place in !(games + engines).contains { $0.lastPathComponent == place.lastPathComponent } }
        if !isRehearsal {
            for id in identities {
                own += ["Caches/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies", "Preferences/\(id).plist",
                        "Saved Application State/\(id).savedState", "WebKit/\(id)"].map(library.appendingPathComponent)
            }
            if let caches { own.append(caches.appendingPathComponent(identities[0])) }
        }
        var steps = [Step(title: "Removing game shortcuts", places: shortcuts), Step(title: "Removing Iridium", places: engine),
                     Step(title: "Removing settings, artwork and logs", places: own)]
        if !keepingGames { steps.append(Step(title: "Removing Steam, games and saves", places: games + [Paths.home])) }
        return steps.map { Step(title: $0.title, places: $0.places.filter { files.fileExists(atPath: $0.path) }) }.filter { !$0.places.isEmpty }
    }

    /// How much room `places` take, as Finder would count it.
    static func size(of places: [URL]) -> Int64 {
        guard !places.isEmpty else { return 0 }
        let lines = Shell.output("/usr/bin/du", ["-sk"] + places.map(\.path)).split(separator: "\n")
        return lines.reduce(0) { $0 + (Int64($1.prefix { $0.isNumber }) ?? 0) * 1024 }
    }

    /// Stops the engine and deletes. `progress` hears each step as it starts, with how far along that is.
    /// - Returns: what couldn't be deleted.
    static func run(keepingGames: Bool, progress: @escaping @MainActor (String, Double) -> Void) async -> [URL] {
        await progress("Stopping Steam", 0)
        Engine.stopEverything()
        await Task.detached { Stores.stopWork() }.value
        for _ in 0..<60 {
            if await Task.detached(operation: { !Engine.snapshot().isRunning }).value { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        let steps = steps(keepingGames: keepingGames)
        if !isRehearsal { identities.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) } }
        var left: [URL] = []
        for (index, step) in steps.enumerated() {
            await progress(step.title, Double(index + 1) / Double(steps.count + 1))
            left += await Task.detached {
                let files = FileManager.default
                return step.places.filter { (try? files.removeItem(at: $0)) == nil && files.fileExists(atPath: $0.path) }
            }.value
            try? await Task.sleep(for: .milliseconds(350))   // long enough to read what went
        }
        if !isRehearsal { GameShortcuts.removeFolderIfEmpty() }
        return left
    }

    /// The last thing Port does: puts itself in the Trash. Only an installed Port; a copy built to be tried out
    /// stays where its builder put it.
    static func trashApp() {
        let app = Bundle.main.bundleURL
        if app.path.contains("/Applications/") { try? FileManager.default.trashItem(at: app, resultingItemURL: nil) }
    }
}

/// The uninstall screens, from the choice to the goodbye.
@MainActor @Observable final class UninstallFlow {
    enum Phase: Equatable { case choosing, running, done }
    var phase = Phase.choosing
    var keepsGames = true
    /// Room taken by the cellar, and by everything else. Unknown until measured.
    var gamesSize: Int64?
    var restSize: Int64?
    var step = ""
    var fraction = 0.0
    var freed: Int64 = 0
    var left: [URL] = []

    init() {
        Task {
            restSize = await Task.detached { Uninstall.size(of: Uninstall.steps(keepingGames: true).flatMap(\.places)) }.value
            gamesSize = await Task.detached { Uninstall.size(of: Uninstall.games.filter { FileManager.default.fileExists(atPath: $0.path) }) }.value
        }
    }

    func start() {
        phase = .running
        freed = (restSize ?? 0) + (keepsGames ? 0 : gamesSize ?? 0)
        Task {
            left = await Uninstall.run(keepingGames: keepsGames) { step, fraction in
                self.step = step
                self.fraction = fraction
            }
            fraction = 1
            try? await Task.sleep(for: .milliseconds(500))
            phase = .done
        }
    }

    func finish() {
        Uninstall.trashApp()
        NSApp.terminate(nil)
    }
}
