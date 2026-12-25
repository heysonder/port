import Foundation

/// Everything Port keeps on disk lives in one folder, apart from what `Uninstall` lists:
///
///     ~/Library/Application Support/Port/
///         Iridium/           the engine: wine (the Wine build) and d3dmetal (Apple's Direct3D-to-Metal layer)
///         Cellar/            where Steam and its games live: a Wine prefix, i.e. a private Windows environment
///         Iridium 27/        the experimental engine, when there is one, and its own cellar, Cellar 27/ (`EngineKind`)
///         Settings/          Settings.json, and the notes the engine reads (MetalFX.txt and the like)
///         Epic/              games from Epic Games, once it is connected, for both engines (`StoreKind.folder`)
///                            Battle.net and its games are in the cellars, beside Steam
///         Artwork/           Covers, Details and Icons of the games
///         Logs/              setup.log, steam.log and Sessions
enum Paths {
    /// The folder, and whether it is still laid out as Port 1.2 and earlier left it (`FolderLayout`).
    private static let place: (home: URL, isOld: Bool) = {
        let url: URL
        if let override = ProcessInfo.processInfo.environment["PORT_HOME"], !override.isEmpty {
            url = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            url = support.appendingPathComponent("Port", isDirectory: true)
        }
        let isOld = !FolderLayout.bringUpToDate(url)
        for folder in isOld ? ["Engine", "Cache/Artwork", "Logs", "Sessions"] : ["Iridium", "Artwork/Covers", "Logs/Sessions", "Settings"] {
            try? FileManager.default.createDirectory(at: url.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        return (url, isOld)
    }()

    /// `PORT_HOME` points Port at another folder, so a clean install can be rehearsed without touching the real one.
    static var home: URL { place.home }
    /// This copy keeps to a folder of its own (`PORT_HOME`), and the real Port may be running beside it.
    static let isApart = ProcessInfo.processInfo.environment["PORT_HOME"].map { !$0.isEmpty } ?? false
    /// Names what macOS keeps for this copy: "sh.cmf.port", unless it is one to be tried beside the real Port.
    static let identity = Bundle.main.bundleIdentifier ?? "sh.cmf.port"
    /// Still laid out as Port 1.2 and earlier left it, until Iridium 26 has been stopped for long enough to tidy it.
    static var isOldLayout: Bool { place.isOld }
    private static func at(_ new: String, old: String) -> URL { home.appendingPathComponent(place.isOld ? old : new) }

    /// The engine in use (`EngineKind.active`).
    static var engine: URL { engine(for: EngineKind.active) }
    /// `PORT_ENGINE` points Iridium 26 at another engine, to try one with the games already here.
    private static let engine26: URL = ProcessInfo.processInfo.environment["PORT_ENGINE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        ?? installedEngine
    static func engine(for kind: EngineKind) -> URL {
        switch kind {
        case .iridium26: engine26
        case .iridium27: iridium27Engine
        }
    }
    /// Where Iridium 27 is, which a development build is given by `scripts/dev/iridium27.sh`. The defaults key
    /// `iridium27.engine` points at another folder (`defaults write sh.cmf.port iridium27.engine <folder>`).
    static var iridium27Engine: URL {
        UserDefaults.standard.string(forKey: "iridium27.engine").flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? home.appendingPathComponent("Iridium 27", isDirectory: true)
    }
    /// Where an engine is installed, whichever one is in use.
    static var installedEngine: URL { at("Iridium", old: "Engine") }
    /// Earlier engines, kept by hand while trying new ones. Port never makes this folder.
    static var engineBackups: URL { home.appendingPathComponent("Engine.previous") }
    /// Iridium 26 keeps Wine in a folder of its own beside D3DMetal; Iridium 27 is one Wine install with D3DMetal inside.
    static var wineRoot: URL { wineRoot(for: EngineKind.active) }
    static func wineRoot(for kind: EngineKind) -> URL {
        kind == .iridium27 ? engine(for: kind) : engine(for: kind).appendingPathComponent("wine")
    }
    static var wine: URL { wineRoot.appendingPathComponent("bin/wine") }
    static var wineserver: URL { wineRoot.appendingPathComponent("bin/wineserver") }
    static var d3dmetal: URL { engine.appendingPathComponent("d3dmetal") }
    /// The window code of Port 1.1, file for file as it was published. The Classic full-screen choice runs it in
    /// place of the engine's own.
    static var classic: URL { engine.appendingPathComponent("classic") }
    /// A second, newer D3DMetal, used only by the games listed in `d3dmetal4Games`. Not every engine has one.
    static var d3dmetal4: URL { engine.appendingPathComponent("d3dmetal-4") }
    /// Install folders of the games that use it, one to a line. The engine reads it as a game starts.
    static var d3dmetal4Games: URL { at("Settings/D3DMetal4.txt", old: "D3DMetal4.txt") }
    /// Where the engine keeps the copies of its loader that Steam and games run from, each named for the Dock
    /// ("Steam", "Red Dead Redemption 2"). The Dock labels a program with the name of the file it runs from.
    static let dockNames: URL? = {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
            .appendingPathComponent("port-dock-names", isDirectory: true).resolvingSymlinksInPath()
    }()

    /// The cellar of the engine in use. Each engine has its own (`EngineKind`).
    static var cellar: URL { cellar(for: EngineKind.active) }
    static func cellar(for kind: EngineKind) -> URL {
        home.appendingPathComponent(kind == .iridium27 ? "Cellar 27" : "Cellar")
    }
    /// Whether Iridium 26 was ever set up here, so that there is something to move to Iridium 27.
    static var hasIridium26Steam: Bool {
        FileManager.default.fileExists(atPath: cellar(for: .iridium26).appendingPathComponent("drive_c/Program Files (x86)/Steam/steamui.dll").path)
    }
    /// What Windows programs see as the C: drive.
    static var drive: URL { cellar.appendingPathComponent("drive_c") }
    static var steam: URL { drive.appendingPathComponent("Program Files (x86)/Steam") }
    static var steamExe: URL { steam.appendingPathComponent("steam.exe") }
    /// Present once Steam's first self-update has unpacked the real client.
    static var steamClient: URL { steam.appendingPathComponent("steamui.dll") }
    static var steamLogin: URL { steam.appendingPathComponent("config/loginusers.vdf") }
    /// Records which display mode the cellar was last set to ("Y" for Retina, "N" for not).
    static var displayMarker: URL { cellar.appendingPathComponent(".port-retina") }

    /// The stores that are connected besides Steam. Not there unless one has been.
    static var stores: URL { home.appendingPathComponent("Settings/Stores.json") }
    /// When games from stores other than Steam were played.
    static var playLog: URL { home.appendingPathComponent("Settings/PlayLog.txt") }

    /// Written once the move from Iridium 26 has been made. An older Port wrote `.port-games-brought` for its
    /// games-only version; a cellar with that counts as moved, and isn't moved again.
    static var movedMarker: URL {
        let old = cellar.appendingPathComponent(".port-games-brought")
        return FileManager.default.fileExists(atPath: old.path) ? old : cellar.appendingPathComponent(".port-moved")
    }

    /// Records which engine build last refreshed the cellar.
    static var engineMarker: URL { cellar.appendingPathComponent(".port-engine") }

    /// Every picture of a game that Port keeps.
    static var pictures: URL { at("Artwork", old: "Cache") }
    static var artwork: URL { at("Artwork/Covers", old: "Cache/Artwork") }
    /// What the store says about each game, for its page.
    static var details: URL { at("Artwork/Details", old: "Cache/Details") }
    /// Files needed for a moment while setting up, which macOS clears away by itself.
    static var scratch: URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(identity).setup", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    static var steamInstaller: URL { scratch.appendingPathComponent("SteamSetup.exe") }
    static var logs: URL { home.appendingPathComponent("Logs") }
    static var settings: URL { at("Settings/Settings.json", old: "Settings.json") }
    /// The motion blur the engine should apply, which it rereads while a game runs.
    static var motionBlur: URL { at("Settings/MotionBlur.txt", old: "MotionBlur.txt") }
    /// There while Port starts a game with Steam kept in the background: on Iridium 27 the add-on keeps Steam's
    /// windows out of sight meanwhile (engine/companion/hide.m).
    static var steamStaysBack: URL { at("Settings/SteamStaysBack", old: "SteamStaysBack") }

    /// The install folders of the games that run DLSS on MetalFX, one to a line. The engine reads it as a game starts.
    static var metalFX: URL { at("Settings/MetalFX.txt", old: "MetalFX.txt") }

    /// The app id of each game, by install folder, which a game's identity in macOS is made from as it starts.
    static var icons: URL { at("Artwork/Icons", old: "Icons") }
    static var gameIDs: URL { at("Settings/GameIDs.txt", old: "GameIDs.txt") }

    /// How each game ran, a line for every minute played, which its rating comes from.
    /// How each game ran, for its performance rating. Kept for each engine on its own: a rating measured on one
    /// engine says nothing about the other, so moving starts each game's afresh, and going back finds the old ones.
    static var sessions: URL {
        EngineKind.active == .iridium27 ? at("Logs/Sessions 27", old: "Sessions 27") : at("Logs/Sessions", old: "Sessions")
    }

    /// Loaded beside every program the engine runs: gives games their identity and records freezes (engine/companion).
    static var companion: URL? { Bundle.main.privateFrameworksURL.map { $0.appendingPathComponent("companion.dylib") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }

    /// The engine packed inside the app, for a Mac that doesn't have one installed yet.
    static var bundledEngine: URL? { Bundle.main.url(forResource: "Engine", withExtension: "aar") }
    /// Which engine that is, and which one is installed.
    static var bundledEngineVersion: URL? { Bundle.main.url(forResource: "EngineVersion", withExtension: "txt") }
    static var engineVersion: URL { engine.appendingPathComponent("version.txt") }
}
