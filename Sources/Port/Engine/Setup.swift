import Foundation
import Observation
import SwiftUI

/// First-run setup. Every step runs with its own windows hidden; this model is the only progress anyone sees.
/// A step whose result is already on disk is skipped, so a failed setup picks up where it stopped.
@MainActor @Observable
final class SetupModel {
    enum Step: Int, CaseIterable {
        case engine, cellar, steam, update

        var title: String {
            switch self {
            case .engine: "Installing the engine"
            case .cellar: "Preparing the cellar"
            case .steam: "Installing Steam"
            case .update: "Updating Steam"
            }
        }

        /// Share of the overall bar, roughly proportional to how long each step takes.
        var weight: Double {
            switch self {
            case .engine: 0.15
            case .cellar: 0.15
            case .steam: 0.05
            case .update: 0.65
            }
        }

        var isDone: Bool {
            let files = FileManager.default
            switch self {
            case .engine: return Engine.isInstalled
            case .cellar: return files.fileExists(atPath: Paths.displayMarker.path)
            case .steam: return files.fileExists(atPath: Paths.steamExe.path)
            case .update: return files.fileExists(atPath: Paths.steamClient.path)
            }
        }
    }

    struct Problem: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private(set) var current: Step?
    private(set) var stepFraction = 0.0
    private(set) var failure: String?
    private(set) var isComplete = false
    var isRunning: Bool { current != nil }

    /// 0...1 across the whole setup.
    var progress: Double {
        guard let current else { return isComplete ? 1 : 0 }
        let earlier = Step.allCases.filter { $0.rawValue < current.rawValue }.map(\.weight).reduce(0, +)
        return min(1, earlier + current.weight * stepFraction)
    }

    /// The progress to show. Between the real updates it keeps inching on, slower and slower, so that a long step never
    /// looks stuck; it stays a little ahead at most, and never runs into the next step.
    private(set) var shown = 0.0

    private func moveShown(_ seconds: Double) {
        guard let current else { return }
        let end = Step.allCases.filter { $0.rawValue <= current.rawValue }.map(\.weight).reduce(0, +)
        if shown < progress { shown = min(progress, shown + max(0.03, (progress - shown) * 1.5) * seconds) }   // catch up smoothly
        else { shown = max(shown, shown + (min(end - 0.005, progress + 0.08) - shown) * 0.04 * seconds) }
    }

    init() { refresh() }

    func refresh() {
        guard !isRunning else { return }
        isComplete = Step.allCases.allSatisfy(\.isDone)
    }

    /// Setup was started from its screen, which stays a moment longer, for the bar to fill.
    var isOnScreen = false

    func start() {
        guard !isRunning else { return }
        isOnScreen = true
        failure = nil
        Task {
            await run()
            if failure == nil { try? await Task.sleep(for: .seconds(1)) }
            withAnimation(.easeOut(duration: 0.4)) { isOnScreen = false }
        }
    }

    /// Runs every unfinished step in order. Returns once setup is complete or a step has failed.
    func run() async {
        let hider = Engine.keepHidden()
        defer { hider.cancel() }
        shown = progress
        let mover = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                moveShown(0.25)
            }
        }
        defer { mover.cancel() }
        for step in Step.allCases where !step.isDone {
            current = step
            stepFraction = 0
            do {
                try await perform(step)
                guard step.isDone else { throw Problem(message: "\(step.title) didn't finish. See setup.log.") }
            } catch {
                failure = error.localizedDescription
                break
            }
        }
        current = nil
        refresh()
    }

    private func perform(_ step: Step) async throws {
        switch step {
        case .engine: try await installEngine()
        case .cellar:
            try await Engine.wine(["wineboot", "-u"])
            await Engine.waitUntilIdle()
            Cellar.tidy()
            Cellar.markCurrent()
            stepFraction = 0.6
            try await WindowsSettings.applySteamDefaults()
            stepFraction = 0.8
            try await WindowsSettings.applyDisplay(retina: true)
        case .steam:
            if !FileManager.default.fileExists(atPath: Paths.steamInstaller.path) {
                let (file, response) = try await URLSession.shared.download(from: Steam.installerURL)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw Problem(message: "Couldn't download the Steam installer. Check the internet connection.")
                }
                try FileManager.default.moveItem(at: file, to: Paths.steamInstaller)
            }
            stepFraction = 0.4
            try await Engine.wine([Paths.steamInstaller.path, "/S"])
            await Engine.waitUntilIdle()
        case .update:
            try await updateSteam()
        }
    }

    /// Unpacks the engine that ships inside the app. Rosetta comes first: the engine is an Intel build.
    private func installEngine() async throws {
        if !Engine.hasRosetta {
            try? await Shell.run("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"], log: "setup.log")
            guard Engine.hasRosetta else {
                throw Problem(message: "Port needs Rosetta. Install it with: softwareupdate --install-rosetta")
            }
        }
        stepFraction = 0.2
        guard let archive = Paths.bundledEngine else {
            throw Problem(message: "This copy of Port has no engine inside it, and none is installed in \(Paths.engine.path).")
        }
        let ticker = Task { @MainActor in   // unpacking reports no progress, so creep toward done
            while !Task.isCancelled, stepFraction < 0.9 {
                stepFraction += 0.03
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        defer { ticker.cancel() }
        try await Shell.run("/usr/bin/aa", ["extract", "-d", Paths.engine.path, "-i", archive.path], log: "setup.log")
        // Files unpacked by a downloaded app inherit its quarantine flag, which stops them from running.
        try? await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", Paths.engine.path], log: "setup.log")
    }

    /// Steam's first launch downloads the real client. Its updater needs a window to run, so it runs for real with
    /// its app kept hidden, and its log drives the progress bar. Steam is stopped once the client is in place.
    private func updateSteam() async throws {
        let logName = "steam-update.log"
        let log = Paths.logs.appendingPathComponent(logName)
        let steam = Shell.process(Paths.wine, ["steam.exe"], environment: Engine.environment(hidden: true), directory: Paths.steam,
                                  log: logName, freshLog: true)
        try steam.run()
        defer { Engine.stopEverything() }

        let deadline = Date().addingTimeInterval(20 * 60)
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(400))
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            if text.contains("Update complete") {
                try await firstStart()
                return
            }
            if let line = text.split(separator: "\n").last(where: { $0.contains("Downloading update (") }),
               let fraction = Self.downloadFraction(String(line)) {
                stepFraction = 0.05 + fraction * 0.6
            } else if text.contains("Extracting package") {
                stepFraction = 0.68
            }
            if !steam.isRunning { throw Problem(message: "Steam's updater quit early. See steam-update.log.") }
        }
        throw Problem(message: "Steam's update timed out.")
    }

    /// The updated Steam starts by itself, checks its files and fetches what it still misses. Left to the first sign-in,
    /// that is a minute of waiting there. It is done once Steam has its sign-in window ready, which nobody sees yet.
    private func firstStart() async throws {
        stepFraction = 0.72
        let log = Paths.steam.appendingPathComponent("logs/console_log.txt"), deadline = Date().addingTimeInterval(3 * 60)
        while Date() < deadline {   // if it takes longer, the rest happens at the first sign-in after all
            try await Task.sleep(for: .milliseconds(500))
            stepFraction = min(0.97, stepFraction + 0.0025)
            if (try? String(contentsOf: log, encoding: .utf8))?.contains("login window painted") == true { break }
        }
        stepFraction = 1
    }

    /// "Downloading update (127,406 of 241,937 KB)..." → 0.53
    static func downloadFraction(_ line: String) -> Double? {
        guard let open = line.range(of: "("), let of = line.range(of: " of "), let end = line.range(of: " KB") else { return nil }
        let number: (Substring) -> Double? = { Double($0.filter(\.isNumber)) }
        guard let done = number(line[open.upperBound..<of.lowerBound]),
              let total = number(line[of.upperBound..<end.lowerBound]), total > 0 else { return nil }
        return min(1, done / total)
    }
}

/// Registry settings inside the cellar, applied by importing a .reg file: one Wine launch for
/// the lot, and no command-line quoting to get wrong (reg.exe mishandles the empty values used below).
enum WindowsSettings {
    private static func importRegistry(_ sections: String) async throws {
        let file = Paths.cache.appendingPathComponent("settings.reg")
        try ("REGEDIT4\n\n" + sections + "\n").write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        try await Engine.wine(["regedit", "/S", file.path])
        await Engine.waitUntilIdle()
    }

    /// What Steam needs to behave under Wine on a Mac. Applied once, when the environment is created.
    static func applySteamDefaults() async throws {
        try await importRegistry(#"""
        ; Wine turns Windows tray icons into Mac menu bar items; Steam's would sit there with its own menu.
        [HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer]
        "NoTrayItemsDisplay"=dword:00000001

        ; CrossOver's own Steam profile turns off GPU-accelerated web views.
        [HKEY_CURRENT_USER\Software\Valve\Steam]
        "GPUAccelWebViews"=dword:00000000

        ; D3DMetal ships stand-in NVIDIA and AMD driver DLLs for games. Steam's browser helper must not load
        ; them (an empty value disables a DLL), or Steam decides the helper has hung and keeps restarting it.
        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\steamwebhelper.exe\DllOverrides]
        "nvapi64"=""
        "nvngx"=""
        "atidxx64"=""

        ; Rockstar's launcher runs on Wine's own Direct3D (see Engine.environment), which only starts it
        ; through OpenGL; through Vulkan the launcher fails the same way it does on D3DMetal.
        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\Launcher.exe\Direct3D]
        "renderer"="gl"

        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\SocialClubHelper.exe\Direct3D]
        "renderer"="gl"
        """#)
    }

    /// Retina mode draws at native pixels, so text is sharp; 192 DPI keeps windows the same physical size.
    static func applyDisplay(retina: Bool) async throws {
        try await importRegistry("""
        [HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
        "RetinaMode"="\(retina ? "Y" : "N")"

        [HKEY_CURRENT_USER\\Control Panel\\Desktop]
        "LogPixels"=dword:\(retina ? "000000c0" : "00000060")
        """)
        try? (retina ? "Y" : "N").write(to: Paths.displayMarker, atomically: true, encoding: .utf8)
    }
}

/// Housekeeping for the cellar folder itself.
enum Cellar {
    /// Identifies the installed engine build: Wine itself decides the cellar is stale by this file's date.
    private static var engineIdentity: String? {
        let stamp = Paths.wineRoot.appendingPathComponent("share/wine/wine.inf")
        let modified = try? stamp.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return modified.map { String(Int($0.timeIntervalSince1970)) }
    }

    /// Notes that the cellar is current with the installed engine.
    static func markCurrent() {
        try? engineIdentity?.write(to: Paths.engineMarker, atomically: true, encoding: .utf8)
    }

    /// An update to Port can bring a newer engine. It is unpacked beside the installed one and takes its place only
    /// once it is all there. Only while nothing runs on it.
    static func replaceOlderEngine() async {
        func version(_ file: URL?) -> String? { file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let archive = Paths.bundledEngine, let new = version(Paths.bundledEngineVersion), version(Paths.engineVersion) != new,
              FileManager.default.isExecutableFile(atPath: Paths.wine.path) else { return }   // setup installs the first one
        let files = FileManager.default, fresh = Paths.home.appendingPathComponent("Engine.new"), old = Paths.home.appendingPathComponent("Engine.old")
        try? files.removeItem(at: fresh)
        try? files.createDirectory(at: fresh, withIntermediateDirectories: true)
        do {
            try await Shell.run("/usr/bin/aa", ["extract", "-d", fresh.path, "-i", archive.path], log: "setup.log")
            try? await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", fresh.path], log: "setup.log")
            guard files.isExecutableFile(atPath: fresh.appendingPathComponent("wine/bin/wine").path) else { throw CocoaError(.fileNoSuchFile) }
            // The newer D3DMetal is an extra that releases don't carry; one put there by hand stays.
            let extra = fresh.appendingPathComponent("d3dmetal-4")
            if files.fileExists(atPath: Paths.d3dmetal4.path), !files.fileExists(atPath: extra.path) { try files.copyItem(at: Paths.d3dmetal4, to: extra) }
            try? files.removeItem(at: old)
            try files.moveItem(at: Paths.engine, to: old)
            do { try files.moveItem(at: fresh, to: Paths.engine) } catch { try files.moveItem(at: old, to: Paths.engine); throw error }
            try? files.removeItem(at: old)
        } catch { try? files.removeItem(at: fresh) }   // the one that was there still works
    }

    /// A new engine build makes Wine refresh the cellar the first time anything runs, and that refresh offers to
    /// download Mono in a dialog. Doing the refresh here, as maintenance, keeps it silent. Does nothing when the
    /// cellar is already current.
    static func refreshForEngine() async {
        guard let identity = engineIdentity,
              (try? String(contentsOf: Paths.engineMarker, encoding: .utf8)) != identity else { return }
        try? await Engine.wine(["wineboot", "-u"])
        await Engine.waitUntilIdle()
        tidy()
        markCurrent()
    }

    /// Engines used to call the Windows user "crossover", CrossOver's name for it; they now say "port". Renames the
    /// user's folder and the paths Windows keeps to it, so nothing a game saved is left behind. A hidden link
    /// stays under the old name, for games that noted a full path. Only while nothing is running in the cellar.
    static func adoptUserName() {
        let files = FileManager.default
        let stamp = Paths.wineRoot.appendingPathComponent("share/wine/port-user")
        guard (try? String(contentsOf: stamp, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "port" else { return }
        keepShaders()
        let users = Paths.drive.appendingPathComponent("users")
        let old = users.appendingPathComponent("crossover"), new = users.appendingPathComponent("port")
        guard (try? files.attributesOfItem(atPath: old.path)[.type] as? FileAttributeType) == .typeDirectory,
              !files.fileExists(atPath: new.path) else { return }

        // Everything is worked out before anything is changed.
        var registry: [(URL, Data, Data)] = []
        for name in ["system.reg", "user.reg", "userdef.reg"] {
            let file = Paths.cellar.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .isoLatin1) else { return }
            let renamed = text
                .replacingOccurrences(of: #"(\\\\users\\\\)crossover"#, with: "$1port", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "CrossOver HTML engine", with: "Wine HTML engine")
            guard let result = renamed.data(using: .isoLatin1) else { return }
            registry.append((file, data, result))
        }
        let backup = Paths.cellar.appendingPathComponent(".before-user-rename", isDirectory: true)
        do {
            try files.createDirectory(at: backup, withIntermediateDirectories: true)
            for (file, data, _) in registry { try data.write(to: backup.appendingPathComponent(file.lastPathComponent)) }
            try files.moveItem(at: old, to: new)
        } catch { return }
        do {
            for (file, _, result) in registry { try result.write(to: file, options: .atomic) }
        } catch {   // back to how it was
            for (file, data, _) in registry { try? data.write(to: file, options: .atomic) }
            try? files.moveItem(at: new, to: old)
            return
        }
        try? files.createSymbolicLink(atPath: old.path, withDestinationPath: "port")
        lchflags(old.path, UInt32(UF_HIDDEN))
    }

    /// macOS keeps the shaders it has finished building in a folder named for the engine's identifier, which used to
    /// be CrossOver's. Brings them along, so that games don't have to build every one again.
    private static func keepShaders() {
        guard let caches = Paths.dockNames?.deletingLastPathComponent() else { return }
        let old = caches.appendingPathComponent("com.codeweavers.CrossOver.wineloader"), new = caches.appendingPathComponent("sh.cmf.port.engine")
        guard FileManager.default.fileExists(atPath: old.path), !FileManager.default.fileExists(atPath: new.path) else { return }
        try? FileManager.default.copyItem(at: old, to: new)
    }

    /// Names the C: drive after the Mac's own disk, so Steam shows "Macintosh HD (C:)", and hides Wine's
    /// bookkeeping (drive mappings and registry files) so the folder shows only the drive in Finder.
    /// The registry files are rewritten whenever Wine saves them, so this is repeated after each session.
    static func tidy() {
        let diskName = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
        try? (diskName + "\n").write(to: Paths.drive.appendingPathComponent(".windows-label"), atomically: true, encoding: .utf8)
        for name in ["dosdevices", "system.reg", "user.reg", "userdef.reg"] {
            var url = Paths.cellar.appendingPathComponent(name)
            var values = URLResourceValues()
            values.isHidden = true
            try? url.setResourceValues(values)
        }
        keepUserFoldersInside()
    }

    /// Wine points the Windows Documents, Downloads, Music, Pictures and Videos folders at the Mac's own, so
    /// games would leave settings and saves in ~/Documents. Making them ordinary folders in the cellar keeps
    /// everything a game writes under Port's folder, where deleting Port's data removes it. Wine only makes
    /// the links when a folder is missing, so real folders stay. Files already written to the Mac's folders
    /// are not moved.
    private static func keepUserFoldersInside() {
        let files = FileManager.default
        let users = Paths.drive.appendingPathComponent("users")
        for user in (try? files.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            for name in ["Documents", "Downloads", "Music", "Pictures", "Videos", "Desktop/My Mac Desktop"] {
                let folder = user.appendingPathComponent(name)
                guard (try? files.destinationOfSymbolicLink(atPath: folder.path)) != nil else { continue }
                try? files.removeItem(at: folder)   // removes the link, not what it points to
                if !name.contains("/") { try? files.createDirectory(at: folder, withIntermediateDirectories: true) }
            }
        }
    }

    /// Leaves Steam a record of a game it has yet to download. It reads these as it starts, and downloads what is
    /// missing without showing anything, as long as the account has the game.
    static func requestInstall(_ game: OwnedGame) throws {
        let apps = Paths.steam.appendingPathComponent("steamapps")
        let record = apps.appendingPathComponent("appmanifest_\(game.id).acf")
        guard !FileManager.default.fileExists(atPath: record.path) else { return }
        let name = game.name.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        // 1026: an update is required (2) and has been started (1024).
        let values = [("appid", String(game.id)), ("Universe", "1"), ("name", name), ("StateFlags", "1026"), ("installdir", game.folder)]
        let text = "\"AppState\"\n{\n" + values.map { "\t\"\($0.0)\"\t\t\"\($0.1)\"\n" }.joined() + "}\n"
        try text.write(to: record, atomically: true, encoding: .utf8)
    }

    /// Removes a game's files and Steam's record of it. Steam must not be running.
    static func delete(_ game: Game) throws {
        let files = FileManager.default
        let apps = game.folder.deletingLastPathComponent().deletingLastPathComponent()   // …/steamapps
        if files.fileExists(atPath: game.folder.path) { try files.removeItem(at: game.folder) }
        for leftover in ["appmanifest_\(game.id).acf", "downloading/\(game.id)", "shadercache/\(game.id)", "workshop/content/\(game.id)",
                         "workshop/appworkshop_\(game.id).acf"] {
            try? files.removeItem(at: apps.appendingPathComponent(leftover))
        }
        // A download that was cut short leaves notes of how far it got, one for each part of the game.
        let downloads = apps.appendingPathComponent("downloading")
        for note in (try? files.contentsOfDirectory(atPath: downloads.path)) ?? [] where note.hasPrefix("state_\(game.id)_") {
            try? files.removeItem(at: downloads.appendingPathComponent(note))
        }
    }
}
