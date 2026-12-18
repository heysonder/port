import Foundation

/// Port 1.2 and earlier kept the engine in "Engine", pictures in "Cache" and "Icons", and settings loose in the
/// folder. This gives each thing its place under a plain name. Renaming is all it does: nothing is copied or deleted
/// except two files that were only ever needed during setup.
enum FolderLayout {
    private static let moves = [
        ("Engine", "Iridium"), ("Cache/Artwork", "Artwork/Covers"), ("Cache/Details", "Artwork/Details"), ("Icons", "Artwork/Icons"),
        ("Sessions", "Logs/Sessions"), ("Settings.json", "Settings/Settings.json"), ("MotionBlur.txt", "Settings/MotionBlur.txt"),
        ("MetalFX.txt", "Settings/MetalFX.txt"), ("GameIDs.txt", "Settings/GameIDs.txt"), ("D3DMetal4.txt", "Settings/D3DMetal4.txt"),
    ]

    /// - Returns: whether the folder has today's layout now. It is left as it was while its engine is running, since
    ///   Steam and games were told where things are, and for a copy of Port that is trying another engine
    ///   (`PORT_ENGINE`), so that the installed Port still finds everything.
    static func bringUpToDate(_ home: URL) -> Bool {
        let files = FileManager.default
        func exists(_ name: String) -> Bool { files.fileExists(atPath: home.appendingPathComponent(name).path) }
        guard moves.contains(where: { exists($0.0) && !exists($0.1) }) else { return true }
        let isTrial = !(ProcessInfo.processInfo.environment["PORT_ENGINE"] ?? "").isEmpty
        let isRunning = Shell.output("/bin/ps", ["-axo", "command="]).contains(home.appendingPathComponent("Engine/wine").path)
        guard !isTrial, !isRunning else { return false }
        for (old, new) in moves where exists(old) && !exists(new) {
            let to = home.appendingPathComponent(new)
            try? files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? files.moveItem(at: home.appendingPathComponent(old), to: to)
        }
        // What is left of "Cache" was only for setup. The folder goes if nothing else is in it.
        let cache = home.appendingPathComponent("Cache")
        for name in ["SteamSetup.exe", "settings.reg", ".DS_Store"] { try? files.removeItem(at: cache.appendingPathComponent(name)) }
        if (try? files.contentsOfDirectory(atPath: cache.path))?.isEmpty == true { try? files.removeItem(at: cache) }
        return !exists("Engine")
    }
}
