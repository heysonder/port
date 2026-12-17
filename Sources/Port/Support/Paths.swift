import Foundation

/// Everything Port keeps on disk lives in one folder:
///
///     ~/Library/Application Support/Port/
///         Engine/wine        the Wine build (bin, lib, share)
///         Engine/d3dmetal    Apple's Direct3D-to-Metal layer
///         Cellar/            where Steam and its games live: a Wine prefix, i.e. a private Windows environment
///         Cache/             poster art and the Steam installer
///         Logs/              setup.log and steam.log
///         Settings.json
enum Paths {
    /// `PORT_HOME` points Port at another folder, so a clean install can be rehearsed without touching the real one.
    static let home: URL = {
        let url: URL
        if let override = ProcessInfo.processInfo.environment["PORT_HOME"], !override.isEmpty {
            url = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            url = support.appendingPathComponent("Port", isDirectory: true)
        }
        for folder in ["Engine", "Cache/Artwork", "Logs", "Sessions"] {
            try? FileManager.default.createDirectory(at: url.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        return url
    }()

    /// `PORT_ENGINE` points it at another engine, to try one with the games already here.
    static let engine: URL = ProcessInfo.processInfo.environment["PORT_ENGINE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        ?? home.appendingPathComponent("Engine")
    static var wineRoot: URL { engine.appendingPathComponent("wine") }
    static var wine: URL { wineRoot.appendingPathComponent("bin/wine") }
    static var wineserver: URL { wineRoot.appendingPathComponent("bin/wineserver") }
    static var d3dmetal: URL { engine.appendingPathComponent("d3dmetal") }
    /// The window code of Port 1.1, file for file as it was published. The Classic full-screen choice runs it in
    /// place of the engine's own.
    static var classic: URL { engine.appendingPathComponent("classic") }
    /// A second, newer D3DMetal, used only by the games listed in `d3dmetal4Games`. Not every engine has one.
    static var d3dmetal4: URL { engine.appendingPathComponent("d3dmetal-4") }
    /// Install folders of the games that use it, one to a line. The engine reads it as a game starts.
    static var d3dmetal4Games: URL { home.appendingPathComponent("D3DMetal4.txt") }
    /// Where the engine keeps the copies of its loader that Steam and games run from, each named for the Dock
    /// ("Steam", "Red Dead Redemption 2"). The Dock labels a program with the name of the file it runs from.
    static let dockNames: URL? = {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
            .appendingPathComponent("port-dock-names", isDirectory: true).resolvingSymlinksInPath()
    }()

    static var cellar: URL { home.appendingPathComponent("Cellar") }
    /// What Windows programs see as the C: drive.
    static var drive: URL { cellar.appendingPathComponent("drive_c") }
    static var steam: URL { drive.appendingPathComponent("Program Files (x86)/Steam") }
    static var steamExe: URL { steam.appendingPathComponent("steam.exe") }
    /// Present once Steam's first self-update has unpacked the real client.
    static var steamClient: URL { steam.appendingPathComponent("steamui.dll") }
    static var steamLogin: URL { steam.appendingPathComponent("config/loginusers.vdf") }
    /// Records which display mode the cellar was last set to ("Y" for Retina, "N" for not).
    static var displayMarker: URL { cellar.appendingPathComponent(".port-retina") }

    /// Records which engine build last refreshed the cellar.
    static var engineMarker: URL { cellar.appendingPathComponent(".port-engine") }

    static var cache: URL { home.appendingPathComponent("Cache") }
    static var artwork: URL { cache.appendingPathComponent("Artwork") }
    /// What the store says about each game, for its page.
    static var details: URL { cache.appendingPathComponent("Details") }
    static var steamInstaller: URL { cache.appendingPathComponent("SteamSetup.exe") }
    static var logs: URL { home.appendingPathComponent("Logs") }
    static var settings: URL { home.appendingPathComponent("Settings.json") }
    /// The motion blur the engine should apply, which it rereads while a game runs.
    static var motionBlur: URL { home.appendingPathComponent("MotionBlur.txt") }

    /// The install folders of the games that run DLSS on MetalFX, one to a line. The engine reads it as a game starts.
    static var metalFX: URL { home.appendingPathComponent("MetalFX.txt") }

    /// The app id of each game, by install folder, which a game's identity in macOS is made from as it starts.
    static var icons: URL { home.appendingPathComponent("Icons", isDirectory: true) }
    static var gameIDs: URL { home.appendingPathComponent("GameIDs.txt") }

    /// How each game ran, a line for every minute played, which its rating comes from.
    static var sessions: URL { home.appendingPathComponent("Sessions") }

    /// Loaded beside every program the engine runs: gives games their identity and records freezes (engine/companion).
    static var companion: URL? { Bundle.main.privateFrameworksURL.map { $0.appendingPathComponent("companion.dylib") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }

    /// The engine packed inside the app, for a Mac that doesn't have one installed yet.
    static var bundledEngine: URL? { Bundle.main.url(forResource: "Engine", withExtension: "aar") }
    /// Which engine that is, and which one is installed.
    static var bundledEngineVersion: URL? { Bundle.main.url(forResource: "EngineVersion", withExtension: "txt") }
    static var engineVersion: URL { engine.appendingPathComponent("version.txt") }
}
