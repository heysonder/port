import AppKit
import Foundation
import notify

/// The Wine engine: how to run it and what is running in it.
enum Engine {
    static let label = "Wine 11.0 · D3DMetal"

    static var isInstalled: Bool {
        if EngineKind.active == .iridium27 { return EngineKind.iridium27IsPresent }
        return FileManager.default.isExecutableFile(atPath: Paths.wine.path)
            && FileManager.default.fileExists(atPath: Paths.d3dmetal.appendingPathComponent("external/libd3dshared.dylib").path)
    }

    /// The engine is built for Intel Macs and runs through Rosetta.
    static var hasRosetta: Bool {
        (try? Shell.process(URL(fileURLWithPath: "/usr/bin/arch"), ["-x86_64", "/usr/bin/true"]).runAndWait()) == 0
    }

    /// Puts the share of the display's resolution back to Port's setting for every program of a session. A game
    /// that picked a smaller size from its own menu puts it back when it quits; this is for one that didn't, so
    /// that Steam and the next game aren't left at its size. See `port_scale_set` in the engine's cocoa_app.m.
    static func restoreRenderScale(_ share: Double, session: String) {
        let name = "sh.cmf.port.scale.\(session)"
        var token: Int32 = 0
        guard notify_register_check(name, &token) == NOTIFY_STATUS_OK else { return }
        defer { notify_cancel(token) }
        var now: UInt64 = 0
        // Both ways in millionths, across in the high half: see port_scale_state.
        let millionths = UInt64((share * 1_000_000).rounded())
        let wanted = millionths << 32 | millionths
        guard notify_get_state(token, &now) == NOTIFY_STATUS_OK, now != 0, now != wanted else { return }   // 0: no game ever changed it
        notify_set_state(token, wanted)
        notify_post(name)
    }

    /// - Parameters:
    ///   - maintenance: for commands that set up the cellar. It stops Wine offering to download
    ///     Mono and Gecko, which would wait on a dialog nobody can see.
    ///   - frameRateCounter: turns on Apple's Metal overlay, cut down to a small FPS readout in the top-left corner.
    ///     It also writes each second's frame times to the log, for looking into a slow game afterwards.
    ///   - recordsFreezes: has games note in the log what was going on whenever no new frame came for a while.
    ///   - fullScreen: whether a game that fills the screen gets a space of its own.
    static func environment(maintenance: Bool = false, frameRateCounter: Bool = false, recordsFreezes: Bool = false, fullScreen: FullScreen = .desktop, renderScale: Double = 1, session: String? = nil, hidden: Bool = false) -> [String: String] {
        if EngineKind.active == .iridium27 {
            return environment27(maintenance: maintenance, frameRateCounter: frameRateCounter, recordsFreezes: recordsFreezes, fullScreen: fullScreen, renderScale: renderScale, session: session, hidden: hidden)
        }
        var env = ProcessInfo.processInfo.environment
        let d3dmetal = Paths.d3dmetal
        env["WINEPREFIX"] = Paths.cellar.path
        env["WINEDEBUG"] = "-all"
        env["WINEMSYNC"] = "1"
        env["MVK_CONFIG_LOG_LEVEL"] = "0"
        // vulkan-1=b: always Wine's own Vulkan loader. Game installers (Rockstar's, for one) replace it in the
        // cellar with the Windows one, which then loads overlay layers that crash the game on a Mac.
        // winedbg.exe=d: a program that crashes just ends. Wine's debugger would open a "Program Error" box and a
        // console for it, and a game's helper that crashes at every start (Aimlabs' web view) covers the game with them.
        env["WINEDLLOVERRIDES"] = maintenance ? "winemenubuilder.exe=d;mscoree,mshtml=" : "winemenubuilder.exe=d;winedbg.exe=d;vulkan-1=b"
        // Wine looks here first, so D3DMetal's Direct3D replaces Wine's own.
        env["WINEDLLPATH"] = d3dmetal.appendingPathComponent("wine").path
        // Rockstar's launcher draws with Direct2D, which D3DMetal has no device for, so it fails to start.
        // Programs named here run on Wine's own Direct3D instead; the games they start still get D3DMetal.
        env["PORT_WINE_DIRECT3D_FOR"] = "launcher.exe;socialclubhelper.exe"
        env["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = d3dmetal.appendingPathComponent("external/libd3dshared.dylib").path
        env["DYLD_FALLBACK_LIBRARY_PATH"] = [
            Paths.wineRoot.appendingPathComponent("lib").path,
            d3dmetal.appendingPathComponent("external").path,
            "/usr/lib",
        ].joined(separator: ":")
        if frameRateCounter {
            env["MTL_HUD_ENABLED"] = "1"
            env["MTL_HUD_ELEMENTS"] = "fps"
            env["MTL_HUD_ALIGNMENT"] = "topleft"
            env["MTL_HUD_SCALE"] = "0.1"     // the overlay never goes narrower than 300 pixels
            env["MTL_HUD_OPACITY"] = "0.8"
            env["MTL_HUD_LOG_ENABLED"] = "1"
            env["MTL_HUD_LOG_SHADER_ENABLED"] = "1"     // and each shader as it is built, to see whether a freeze was waiting for one
        }
        if maintenance || hidden, let companion = Paths.companion {   // nothing Port does by itself puts a window up
            env["DYLD_INSERT_LIBRARIES"] = companion.path
            env["PORT_HIDE_WINDOWS"] = "1"
        } else if let companion = Paths.companion {
            env["DYLD_INSERT_LIBRARIES"] = companion.path
            env["PORT_GAME_IDS"] = Paths.gameIDs.path
            env["PORT_ICONS"] = Paths.icons.path
            try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)   // the add-on only writes into it
            env["PORT_SESSIONS"] = Paths.sessions.path
            if recordsFreezes { env["PORT_RECORD_FREEZES"] = "1" }
        }
        env["PORT_MOTION_BLUR_FILE"] = Paths.motionBlur.path
        env["PORT_METALFX_FILE"] = Paths.metalFX.path
        if fullScreen != .desktop { env["PORT_FULLSCREEN_SPACE"] = fullScreen.engineSetting }
        if fullScreen != .desktop, renderScale < 1 { env["PORT_RENDER_SCALE"] = String(renderScale) }   // Classic's window files don't know it
        // Names the session, so that its programs can agree on a resolution a game picks from its own menu (patch 0042).
        if fullScreen != .desktop, let session { env["PORT_SESSION"] = session }
        env["PORT_GPU"] = GraphicsCard.description
        // First in the search, but the engine passes over it except for the games that use it.
        if FileManager.default.fileExists(atPath: Paths.d3dmetal4.path) {
            env["WINEDLLPATH"] = [Paths.d3dmetal4, d3dmetal].map { $0.appendingPathComponent("wine").path }.joined(separator: ":")
            env["PORT_D3DMETAL4"] = Paths.d3dmetal4.path
            env["PORT_D3DMETAL4_FILE"] = Paths.d3dmetal4Games.path
        }
        // Classic: Wine finds 1.1's window code before its own, and never loads the newer one.
        if fullScreen == .desktop, !maintenance, FileManager.default.fileExists(atPath: Paths.classic.appendingPathComponent("x86_64-unix/winemac.so").path) {
            env["WINEDLLPATH"] = [Paths.classic.path, env["WINEDLLPATH"]].compactMap { $0 }.joined(separator: ":")
        }
        return env
    }

    /// Iridium 27's environment: what Iridium 26's does, for an engine that has D3DMetal 4 built in, Apple's
    /// translator for Intel code and no Rosetta. Left out: the second D3DMetal (there is only D3DMetal 4) and
    /// Classic's window files (Port 1.1's, for Intel). The game resolution and session are patch 0127, motion blur
    /// and competitive mode patch 0128 (engine/work/native/port-patches/PORTING.md).
    /// See engine/work/native/steam-ir.sh, the script this was first worked out in.
    private static func environment27(maintenance: Bool, frameRateCounter: Bool, recordsFreezes: Bool, fullScreen: FullScreen, renderScale: Double, session: String?, hidden: Bool) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let engine = Paths.engine
        env["WINEPREFIX"] = Paths.cellar.path
        env["WINEDEBUG"] = "-all"
        env["WINEMSYNC"] = "1"   // patch 0125
        env["MVK_CONFIG_LOG_LEVEL"] = "0"
        // The Windows user is called "port", as on Iridium 26, where patch 0026 names it. Wine 12 takes the name
        // from USER, so the Mac account's name never reaches Steam or a game. Set from the start: the user's folder
        // and the logins Windows keeps are made under this name.
        env["USER"] = "port"
        // D3DMetal 4's DLLs are builtins (in lib/d3dmetal from 27.2), and win over any a game brings along.
        // Not nvapi64 and nvngx: those stay as the cellar says, so Steam's browser helper keeps them off.
        // steam.exe=d while maintaining: Steam puts itself in Windows' Run list, and Wine 12's wineboot -u starts
        // what is there. Waiting for the cellar to go idle would then wait for a Steam nobody sees.
        // Not vulkan-1 here, which would beat the cellar's own rule: Wine's loader for everything, as on Iridium 26,
        // but Steam's for its browser helper, which draws with it (`WindowsSettings.applyIridium27Defaults`).
        env["WINEDLLOVERRIDES"] = maintenance ? "winemenubuilder.exe=d;steam.exe=d;mscoree,mshtml=" : "winemenubuilder.exe=d;winedbg.exe=d;d3d10,d3d11,d3d12,d3d12core,dxgi=b"
        // From 27.2 D3DMetal is in a folder of its own, searched before Wine's (patch 0105), as on Iridium 26, and
        // the programs named next skip it (patch 0106): Rockstar's launcher draws with Direct2D, which D3DMetal has
        // no device for, so it runs on Wine's own Direct3D, which 0132 lets reach Direct3D 10 on macOS's OpenGL.
        // In 27.1 D3DMetal was copied over Wine's own, so there was nothing to skip to and the launcher never started.
        let d3dmetal = engine.appendingPathComponent("lib/d3dmetal")
        if FileManager.default.fileExists(atPath: d3dmetal.path) { env["WINEDLLPATH"] = d3dmetal.path }
        // Only the launcher: Social Club's browser draws through ANGLE, which on Iridium 26 used Vulkan, and Wine 12
        // here has none, so on Wine's own Direct3D it found nothing to draw with and the sign-in never showed.
        // On D3DMetal its ANGLE has Direct3D 11.
        env["PORT_WINE_DIRECT3D_FOR"] = "launcher.exe"   // patch 0106
        // FreeType, GnuTLS and SDL are opened by name. The engine carries its own copies in lib/external
        // (scripts/dev/iridium27.sh pack), so nothing comes from Homebrew, which only a development Mac has.
        env["DYLD_FALLBACK_LIBRARY_PATH"] = [
            engine.appendingPathComponent("lib").path,
            engine.appendingPathComponent("lib/external").path,
            "/usr/lib",
        ].joined(separator: ":")
        // Deadlock turns off building shaders in the background when an NVIDIA card's revision is below 0xA1.
        // Patch 0107 sets it too, for the games it names a card for; this covers D3DMetal's own card in the rest.
        env["D3DM_DEVICE_REVISION"] = "0xa1"
        if frameRateCounter {
            env["MTL_HUD_ENABLED"] = "1"
            env["MTL_HUD_ELEMENTS"] = "fps"
            env["MTL_HUD_ALIGNMENT"] = "topleft"
            env["MTL_HUD_SCALE"] = "0.1"
            env["MTL_HUD_OPACITY"] = "0.8"
            env["MTL_HUD_LOG_ENABLED"] = "1"
            env["MTL_HUD_LOG_SHADER_ENABLED"] = "1"
        }
        // The add-on hides what Port runs by itself. For a game it gives the game its identity for the Games app
        // (found from the game's command line, as Wine 12 has no Dock-named copies of the loader), its icon, the
        // play rating and the freeze log.
        if maintenance || hidden, let companion = Paths.companion {
            env["DYLD_INSERT_LIBRARIES"] = companion.path
            env["PORT_HIDE_WINDOWS"] = "1"
        } else if let companion = Paths.companion {
            env["DYLD_INSERT_LIBRARIES"] = companion.path
            env["PORT_GAME_IDS"] = Paths.gameIDs.path
            env["PORT_ICONS"] = Paths.icons.path
            try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)   // the add-on only writes into it
            env["PORT_SESSIONS"] = Paths.sessions.path
            if recordsFreezes { env["PORT_RECORD_FREEZES"] = "1" }
            // Steam started without -silent shows its windows; the add-on keeps them out of sight while this file is there.
            env["PORT_STEAM_BACK_FILE"] = Paths.steamStaysBack.path
        }
        // Patch 0128: motion blur, armed when a game starts with it on (off costs nothing), and competitive mode,
        // a file named "competitive" beside this one.
        env["PORT_MOTION_BLUR_FILE"] = Paths.motionBlur.path
        // Patch 0107: the games listed there get DLSS on MetalFX, shown as the card PORT_GPU names.
        env["PORT_METALFX_FILE"] = Paths.metalFX.path
        env["PORT_GPU"] = GraphicsCard.description
        if fullScreen != .desktop { env["PORT_FULLSCREEN_SPACE"] = fullScreen.engineSetting }   // patches 0121 to 0124
        // Patch 0127, Iridium 26's 0042: the game resolution, and the session whose programs agree on one a game
        // picks from its own menu. Only with a space of its own, as on Iridium 26.
        if fullScreen != .desktop, renderScale < 1 { env["PORT_RENDER_SCALE"] = String(renderScale) }
        if fullScreen != .desktop, let session { env["PORT_SESSION"] = session }
        return env
    }

    /// Runs a Wine command that maintains the cellar and waits for it.
    static func wine(_ arguments: [String]) async throws {
        try await Shell.run(Paths.wine, arguments, environment: environment(maintenance: true), log: "setup.log")
    }

    /// Starts a game by itself, in the surroundings Steam's games get from Steam (`Steam.run`), for a store whose own
    /// launcher isn't there to do it. Windows' own "start" starts it and stays until it ends, so that the game is
    /// begun by a Windows program: that is when the engine names it for the Dock and shows macOS its whole path, which
    /// is how Port finds it again. Ending the returned process ends a game that has yet to come up.
    /// - Parameter program: the game's program, as Windows sees it.
    /// - Parameter extra: what it needs in its environment besides, and `overrides` is for the choice of DLLs there.
    static func start(_ program: String, _ arguments: [String], in directory: URL, extra: [String: String] = [:], overrides: String? = nil, log: String = "game.log", frameRateCounter: Bool, recordsFreezes: Bool, fullScreen: FullScreen, renderScale: Double, session: String) throws -> Process {
        try? "port: \(EngineKind.active.title), \(program)\n".write(to: Paths.logs.appendingPathComponent(log), atomically: true, encoding: .utf8)
        var environment = environment(frameRateCounter: frameRateCounter, recordsFreezes: recordsFreezes, fullScreen: fullScreen, renderScale: renderScale, session: session)
        environment.merge(extra) { $1 }
        if let overrides { environment["WINEDLLOVERRIDES"] = [environment["WINEDLLOVERRIDES"], overrides].compactMap { $0 }.joined(separator: ";") }
        let process = Shell.process(Paths.wine, ["start", "/exec", program] + arguments, environment: environment, directory: directory, log: log)
        try process.run()
        return process
    }

    /// Waits until every program in the cellar has exited.
    static func waitUntilIdle() async {
        try? await Shell.run(Paths.wineserver, ["-w"], environment: environment(), log: "setup.log")
    }

    /// Ends every program in the cellar.
    static func stopEverything() {
        try? Shell.process(Paths.wineserver, ["-k"], environment: environment()).run()
    }

    /// Asks programs to close, the way clicking a window's close button does, so that a game can save first.
    /// Nothing is ended: a program may ask a question first, or take no notice.
    /// - Parameter commands: each program's command, as a snapshot lists it.
    static func askToClose(_ commands: [String]) {
        var names: Set<String> = []
        for command in commands {
            guard let end = command.range(of: ".exe", options: .caseInsensitive) else { continue }
            let path = command[..<end.upperBound]
            names.insert(String(path[(path.lastIndex(of: "\\").map(path.index(after:)) ?? path.startIndex)...]))
        }
        for name in names {   // without /F, taskkill sends each of the program's windows a close message
            try? Shell.process(Paths.wine, ["taskkill", "/IM", name], environment: environment()).run()
        }
    }

    // MARK: What is running

    struct Snapshot {
        /// The engine's server process, which identifies one Steam session.
        var server: Int32?
        /// Windows programs, as (pid, "C:\path\program.exe arguments").
        var programs: [(pid: Int32, command: String)] = []

        var isRunning: Bool { server != nil }

        /// "C:\…", "z:\…": how a Windows program's command begins. Nothing else on a Mac starts this way.
        static func startsWithDrive(_ command: String) -> Bool {
            let start = command.prefix(3)
            return start.count == 3 && start.first!.isASCII && start.first!.isLetter && start.dropFirst() == ":\\"
        }

        /// The same command with its program written the usual way: Battle.net starts its own as "C:/Program Files…".
        /// Only the program, up to ".exe": what follows is the program's business.
        static func withBackslashes(_ command: String) -> String {
            guard command.dropFirst().hasPrefix(":/"), let end = command.range(of: ".exe", options: .caseInsensitive)?.upperBound else { return command }
            return command[..<end].replacingOccurrences(of: "/", with: "\\") + command[end...]
        }

        /// The program a command runs, lowercased: "c:\\…\\steamwebhelper.exe" without what was passed to it. A
        /// helper's arguments name steam.exe too, so the whole command can't say which of the two it is.
        static func program(of command: String) -> String {
            let command = command.lowercased()
            return command.range(of: ".exe").map { String(command[..<$0.upperBound]) } ?? command
        }

        private static func isSteamItself(_ command: String) -> Bool {
            let program = program(of: command)
            return program == "steam.exe" || program.hasSuffix("\\steam.exe")
        }

        private static func isSteamHelper(_ command: String) -> Bool { program(of: command).hasSuffix("\\steamwebhelper.exe") }

        /// Steam's client and its browser helpers.
        var steam: [Int32] {
            programs.filter { Self.isSteamItself($0.command) || Self.isSteamHelper($0.command) }.map(\.pid)
        }

        /// Steam's browser helpers when Steam itself is gone. One of them can keep running after Steam quits.
        var strandedHelpers: [Int32] {
            guard !programs.contains(where: { Self.isSteamItself($0.command) }) else { return [] }
            return programs.filter { Self.isSteamHelper($0.command) }.map(\.pid)
        }

        /// Processes started from a game's install folder.
        func processes(of game: Game) -> [Int32] { programs(of: game).map(\.pid) }

        func programs(of game: Game) -> [(pid: Int32, command: String)] {
            let folders = game.windowsFolders.map { $0.lowercased() }
            guard !folders.isEmpty else { return [] }
            return programs.filter { program in
                let command = program.command.lowercased()
                return folders.contains { command.hasPrefix($0) }
            }
        }
    }

    private static let recent = NSLock()
    nonisolated(unsafe) private static var recentLook: (at: Date, snapshot: Snapshot)?

    /// One `ps` call's view of the engine.
    /// - Parameter age: a look this many seconds old or newer will do. Several things watch a game start at once;
    ///   with this they share one `ps` where each ran its own, several times a second.
    static func snapshot(noOlderThan age: TimeInterval = 0) -> Snapshot {
        if age > 0, let look = recent.withLock({ recentLook }), Date().timeIntervalSince(look.at) < age { return look.snapshot }
        let result = look()
        recent.withLock { recentLook = (Date(), result) }
        return result
    }

    private static func look() -> Snapshot {
        var result = Snapshot()
        let engine = Paths.wineRoot.path
        for line in Shell.output("/bin/ps", ["-axo", "pid=,command="]).split(separator: "\n") {
            let trimmed = line.drop { $0 == " " }
            guard let space = trimmed.firstIndex(of: " "), let pid = Int32(trimmed[..<space]) else { continue }
            let command = Snapshot.withBackslashes(String(trimmed[trimmed.index(after: space)...]))
            if command.contains(engine), command.contains("wineserver"), !command.hasSuffix(" -w"), !command.hasSuffix(" -k") {
                result.server = pid
            }
            // Steam's own process keeps the bare "steam.exe …" it was started with; everything else shows a full path.
            // Any drive letter: a library on another disk runs from D: or Z:, not from C:.
            if Snapshot.startsWithDrive(command) || command.lowercased().hasPrefix("steam.exe") {
                result.programs.append((pid, command))
            }
        }
        if result.server == nil { result.programs = [] }
        // `ps` shows Windows programs by their Windows names, which don't say whose they are. A copy of Port in a folder
        // of its own must not take the real Port's Steam for its own, and stop it.
        if Paths.isApart { result.programs.removeAll { !isOurs($0.pid) } }
        return result
    }

    /// Whether a program runs from this engine's own files, or from the copies of its loader made for the Dock.
    private static func isOurs(_ pid: Int32) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let path = String(cString: buffer)
        return [Paths.engine.resolvingSymlinksInPath().path, Paths.dockNames?.path].compactMap { $0 }.contains { path.hasPrefix($0 + "/") }
    }

    /// Wine's programs appear to macOS as ordinary apps running the engine's loader, or for Steam and games, a
    /// copy of it named for the Dock.
    @MainActor static func apps() -> [NSRunningApplication] {
        let folders = [Paths.engine.resolvingSymlinksInPath().path, Paths.dockNames?.path].compactMap { $0.map { $0 + "/" } }
        return NSWorkspace.shared.runningApplications.filter { app in
            guard let path = app.executableURL?.resolvingSymlinksInPath().path else { return false }
            return folders.contains { path.hasPrefix($0) }
        }
    }

    /// Whether any of these processes has opened a real window, on any Space, minimized or not. Every Wine program
    /// also owns small windows it never shows, which don't count.
    static func hasWindow(_ processes: [Int32]) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard let owner = window[kCGWindowOwnerPID as String] as? Int32, processes.contains(owner),
                  window[kCGWindowAlpha as String] as? Double ?? 1 > 0,   // Steam's updater is there, but invisible
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
            else { return false }
            let isShown = window[kCGWindowIsOnscreen as String] as? Bool ?? false
            return isShown ? bounds.width > 200 && bounds.height > 150 : bounds.width > 600 && bounds.height > 400
        }
    }

    /// Hides every engine window until the returned task is cancelled, so setup shows only Port's own progress.
    @MainActor static func keepHidden() -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled {
                apps().filter { !$0.isHidden }.forEach { $0.hide() }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }
}

private extension Process {
    func runAndWait() throws -> Int32 {
        try run()
        waitUntilExit()
        return terminationStatus
    }
}
