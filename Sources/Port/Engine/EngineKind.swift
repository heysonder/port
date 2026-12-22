import Foundation

/// Which engine runs Steam and the games. Iridium 26 is the one Port comes with: CrossOver's Wine for Intel, through
/// Rosetta, with D3DMetal 3. Iridium 27, for macOS 27.3 and later: upstream Wine 12 built for Apple silicon, D3DMetal 4 and
/// Apple's own translator for Intel code, with no Rosetta (engine/work/native, port-patches/PORTING.md there).
///
/// Each has its own engine folder and its own cellar, so that one never opens what the other wrote: a cellar that a
/// newer Wine has updated may not go back, and logins and saves live in it. The one in use (`active`) only changes
/// while neither is running, and everything in `Paths` follows it.
enum EngineKind: String, Codable, CaseIterable {
    case iridium26
    case iridium27

    var title: String { self == .iridium26 ? "Iridium 26" : "Iridium 27" }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current = forced ?? .iridium26

    /// The engine `Paths` and `Engine` work with now. Set by AppModel, from the setting, while nothing runs.
    static var active: EngineKind {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    /// `PORT_IRIDIUM=27` starts a copy of Port on Iridium 27 whatever the setting says, for rehearsing its setup
    /// without a window (`Port --setup`).
    static var forced: EngineKind? {
        switch ProcessInfo.processInfo.environment["PORT_IRIDIUM"] {
        case "27": .iridium27
        case "26": .iridium26
        default: nil
        }
    }

    /// Downloaded by setup the first time it is chosen (`Iridium27Download`); a development build also finds it where
    /// `scripts/dev/iridium27.sh install` puts it. Not on a folder still laid out as Port 1.2 left it, which
    /// Iridium 26 has to bring up to date first.
    static var iridium27IsPresent: Bool {
        guard !Paths.isOldLayout else { return false }
        let engine = Paths.engine(for: .iridium27), files = FileManager.default
        return files.isExecutableFile(atPath: engine.appendingPathComponent("bin/wine").path)
            && files.isExecutableFile(atPath: engine.appendingPathComponent("bin/wineserver").path)
            && files.fileExists(atPath: engine.appendingPathComponent("lib/external/libd3dshared.dylib").path)
    }

    /// Present, or to be downloaded by setup: it can be chosen. Only on the macOS its programs were built for.
    static var iridium27IsAvailable: Bool {
        iridium27IsPresent || (!Paths.isOldLayout && Iridium27Download.macOSIsRecentEnough)
    }

    /// What a first setup starts out with, and what is marked as recommended: Iridium 27 on a macOS that can run it.
    /// A Mac already set up with Iridium 26 keeps it until its owner moves.
    static var recommended: EngineKind {
        !Paths.isOldLayout && Iridium27Download.macOSIsRecentEnough ? .iridium27 : .iridium26
    }

    /// Whether this engine's wineserver is running, whichever engine is active. Port looks only at the active one;
    /// this is for not switching away from one that is still up.
    func isRunning() -> Bool {
        let root = Paths.wineRoot(for: self).path + "/"
        return Shell.output("/bin/ps", ["-axo", "command="]).split(separator: "\n").contains { line in
            line.hasPrefix(root) && line.contains("wineserver") && !line.hasSuffix(" -w") && !line.hasSuffix(" -k")
        }
    }

    // MARK: What each engine has

    /// The raw mouse, its pacing and competitive mode (Iridium 26 patches 0025, 0039 to 0041). Iridium 27 uses
    /// Wine 12's own mouse, which needs none of them.
    var hasMousePatches: Bool { self == .iridium26 }
    /// Added motion blur (patch 0005), not carried over: D3DMetal 4 presents frames another way.
    var hasMotionBlur: Bool { self == .iridium26 }
    /// A game resolution below the display's (patch 0042), not carried over yet.
    var hasRenderScale: Bool { self == .iridium26 }
    /// Steam started with -silent. Wine 12's Steam then never gets past its own launch step and the game doesn't
    /// start, so on Iridium 27 Steam starts normally and Port keeps its windows hidden as it does anyway.
    var startsSteamSilently: Bool { self == .iridium26 }
}

/// The Iridium 27 that Port downloads: Iridium27.aar on a pre-release of Port's GitHub repository, signed with the key
/// Port's own updates are signed with (Iridium27.aar.sig, scripts/dev/iridium27.sh sign). `sign` writes the numbers
/// below; the defaults key `iridium27.url` points a development build at another archive (a file:// address is
/// unpacked where it is), whose signature is next to it with .sig added and is checked all the same.
enum Iridium27Download {
    static let version = "27.4"
    static let tag = "iridium-27.4"
    /// Bytes of the download, and of the engine unpacked; 0 until `sign` has written them (sizes then go unchecked).
    static let size: Int64 = 232055629
    static let unpackedSize: Int64 = 1205596160
    /// The newest macOS any of its programs was built for.
    static let minimumMacOS = "27.3"

    static var url: URL {
        if let address = UserDefaults.standard.string(forKey: "iridium27.url"), !address.isEmpty, let url = URL(string: address) { return url }
        return URL(string: "https://github.com/heysonder/port/releases/download/\(tag)/Iridium27.aar")!   // Updater.repository
    }
    static var signatureURL: URL { url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".sig") }
    /// The archive named here is the one these numbers are about; another one's are only known once it is here.
    static var isTheRelease: Bool { UserDefaults.standard.string(forKey: "iridium27.url").map(\.isEmpty) ?? true }

    static var macOSIsRecentEnough: Bool {
        let parts = minimumMacOS.split(separator: ".").compactMap { Int($0) }
        let wanted = OperatingSystemVersion(majorVersion: parts.first ?? 0, minorVersion: parts.count > 1 ? parts[1] : 0, patchVersion: parts.count > 2 ? parts[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(wanted)
    }
}
