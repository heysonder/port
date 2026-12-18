import AppKit

/// Takes Port off the Mac, with everything it put there. Dragging the app to the Trash can't do this: macOS runs
/// nothing of an app that is thrown away.
enum Uninstall {
    /// Port's own name for itself, and the names its engine's programs go by. macOS files caches and preferences
    /// under these.
    private static let identities = ["sh.cmf.port", "sh.cmf.port.engine", "sh.cmf.port.wine"]

    /// What Port keeps outside its own folder. A copy that is being rehearsed in another folder (`PORT_HOME`) has
    /// none of this to itself, so it leaves it alone.
    static var elsewhere: [URL] {
        guard ProcessInfo.processInfo.environment["PORT_HOME"] == nil else { return [] }
        let files = FileManager.default
        let library = files.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        var places = [files.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Port Games"), Paths.scratch]
        for id in identities {
            places += ["Caches/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies", "Preferences/\(id).plist",
                       "Saved Application State/\(id).savedState", "WebKit/\(id)"].map(library.appendingPathComponent)
        }
        // The system's own cache folder for this user: shaders built for this Mac, and the engine under each game's name.
        if let caches = Paths.dockNames?.deletingLastPathComponent() {
            places += (["port-dock-names", "d3dm"] + identities).map(caches.appendingPathComponent)
        }
        return places.filter { files.fileExists(atPath: $0.path) }
    }

    /// Everything that goes. With `keepingGames`, the cellar stays: Steam, the games and what they saved.
    static func targets(keepingGames: Bool) -> [URL] {
        let files = FileManager.default
        guard keepingGames else { return [Paths.home] + elsewhere }
        let inside = (try? files.contentsOfDirectory(at: Paths.home, includingPropertiesForKeys: nil)) ?? []
        return inside.filter { $0.lastPathComponent != Paths.cellar.lastPathComponent } + elsewhere
    }

    /// Stops the engine, deletes, and puts the app itself in the Trash. Port quits when this returns.
    /// - Returns: what couldn't be deleted.
    @discardableResult static func run(keepingGames: Bool) async -> [URL] {
        Engine.stopEverything()
        for _ in 0..<60 {
            if await Task.detached(operation: { !Engine.snapshot().isRunning }).value { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        let files = FileManager.default
        let goes = targets(keepingGames: keepingGames)
        identities.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
        let left = await Task.detached { goes.filter { (try? files.removeItem(at: $0)) == nil && files.fileExists(atPath: $0.path) } }.value
        // Only an installed Port: a copy built to be tried out stays where its builder put it.
        let app = Bundle.main.bundleURL
        if app.path.contains("/Applications/") { try? files.trashItem(at: app, resultingItemURL: nil) }
        return left
    }
}
