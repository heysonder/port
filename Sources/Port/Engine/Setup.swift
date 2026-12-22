import CryptoKit
import Foundation
import Observation
import SwiftUI

/// First-run setup. Every step runs with its own windows hidden; this model is the only progress anyone sees.
/// A step whose result is already on disk is skipped, so a failed setup picks up where it stopped.
@MainActor @Observable
final class SetupModel {
    enum Step: Int, CaseIterable {
        /// `move` is Iridium 27's only: once its Steam is ready, everything comes over from Iridium 26 (`Cellar.moveFromIridium26`).
        case engine, cellar, steam, update, move

        var title: String {
            switch self {
            case .engine: EngineKind.active == .iridium27 ? "Downloading Iridium 27" : "Installing the engine"
            case .cellar: "Preparing the cellar"
            case .steam: "Installing Steam"
            case .move: Paths.hasIridium26Steam ? "Bringing your games, saves and sign-in" : "Finishing up"
            case .update: "Updating Steam"
            }
        }

        /// Share of the overall bar, roughly proportional to how long each step takes.
        var weight: Double {
            switch self {
            case .engine: 0.15
            case .cellar: 0.15
            case .steam: 0.05
            case .move: EngineKind.active == .iridium27 ? 0.05 : 0
            case .update: 0.65
            }
        }

        var isDone: Bool {
            let files = FileManager.default
            switch self {
            case .engine: return Engine.isInstalled
            case .cellar: return files.fileExists(atPath: Paths.displayMarker.path)
            case .steam: return files.fileExists(atPath: Paths.steamExe.path)
            case .move: return EngineKind.active == .iridium26 || files.fileExists(atPath: Paths.movedMarker.path)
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
            if failure == nil {
                SetupMusic.shared.end()
                try? await Task.sleep(for: .seconds(1))
            }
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
            if EngineKind.active == .iridium27 { try await WindowsSettings.applyIridium27Defaults() }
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
        case .move:
            try await Cellar.moveFromIridium26 { fraction in self.stepFraction = fraction }
        case .update:
            try await updateSteam()
        }
    }

    /// Unpacks the engine that ships inside the app. Rosetta comes first: the engine is an Intel build.
    private func installEngine() async throws {
        if EngineKind.active == .iridium27 { return try await downloadIridium27() }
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

    /// Iridium 27 isn't in the app: it is downloaded the first time it is chosen (`Iridium27Download`), checked
    /// against the signature made with Port's update key, unpacked beside where it goes, and put in place once it is
    /// all there. Nothing is unpacked from a file whose signature doesn't match. A file:// address (`iridium27.url`,
    /// for development) is checked and unpacked where it is.
    private func downloadIridium27() async throws {
        let url = Iridium27Download.url, files = FileManager.default
        let engine = Paths.iridium27Engine, fresh = engine.appendingPathExtension("new")
        try? files.removeItem(at: fresh)   // what a setup that stopped part way left
        try Self.checkRoomForIridium27(downloading: !url.isFileURL, unpackingIn: engine.deletingLastPathComponent())
        let signature = try await Self.iridium27Signature()
        var archive = url
        if !url.isFileURL {
            archive = try await download(url) { fraction in self.stepFraction = fraction * 0.7 }
        }
        defer { if !url.isFileURL { try? files.removeItem(at: archive) } }
        stepFraction = 0.7
        try await Task.detached { try Self.verifyIridium27(archive, signature: signature) }.value
        try files.createDirectory(at: fresh, withIntermediateDirectories: true)
        let ticker = Task { @MainActor in   // unpacking reports no progress
            while !Task.isCancelled, stepFraction < 0.95 { stepFraction += 0.01; try? await Task.sleep(for: .milliseconds(300)) }
        }
        defer { ticker.cancel() }
        do {
            do { try await Shell.run("/usr/bin/aa", ["extract", "-d", fresh.path, "-i", archive.path], log: "setup.log") } catch {
                throw Problem(message: Self.isLowOnSpace(at: fresh) ? Self.noRoomMessage : "Iridium 27 couldn't be unpacked. See setup.log.")
            }
            try? await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", fresh.path], log: "setup.log")
            guard files.isExecutableFile(atPath: fresh.appendingPathComponent("bin/wine").path) else { throw Problem(message: "The Iridium 27 download wasn't a whole engine.") }
            // The signature covers the file, not what it says it is: an older release mustn't pass for this one.
            let unpacked = (try? String(contentsOf: fresh.appendingPathComponent("version.txt"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            if Iridium27Download.isTheRelease, unpacked != Iridium27Download.version {
                throw Problem(message: "The Iridium 27 download isn't the version this Port expects (\(unpacked ?? "none"), not \(Iridium27Download.version)), so it wasn't installed.")
            }
            try? files.removeItem(at: engine)   // only ever an engine that didn't finish: a whole one counts as installed
            try files.moveItem(at: fresh, to: engine)
        } catch {
            try? files.removeItem(at: fresh)
            throw error
        }
    }

    nonisolated private static let noRoomMessage = "There isn't enough free space on this Mac for Iridium 27. Make some room and try again."

    /// Room for the download and the unpacked engine, with a little to spare, before a byte is downloaded.
    private static func checkRoomForIridium27(downloading: Bool, unpackingIn folder: URL) throws {
        let spare: Int64 = 1 << 30
        // Before `sign` has written the numbers, the sizes of the engine as it was first packed stand in.
        let size = Iridium27Download.size > 0 ? Iridium27Download.size : 240_000_000
        let unpacked = Iridium27Download.unpackedSize > 0 ? Iridium27Download.unpackedSize : 1_300_000_000
        func free(_ url: URL) -> (bytes: Int64, volume: NSObject?)? {
            // What macOS would free for something important counts; on some volumes only the plain figure is known.
            guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIdentifierKey]) else { return nil }
            let bytes = max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
            return bytes > 0 ? (bytes, values.volumeIdentifier as? NSObject) : nil
        }
        guard let target = free(folder) else { return }   // can't tell: let the unpacking say
        var needed = unpacked + spare
        if downloading, let scratch = free(Paths.scratch) {
            if scratch.volume != nil, scratch.volume?.isEqual(target.volume) == true { needed += size }
            else if scratch.bytes < size + spare / 4 { throw Problem(message: noRoomMessage) }
        }
        guard target.bytes >= needed else {
            let format = ByteCountFormatter()
            throw Problem(message: "Iridium 27 needs \(format.string(fromByteCount: needed)) of free space, and this Mac has \(format.string(fromByteCount: target.bytes)). Make some room and try again.")
        }
    }

    private static func isLowOnSpace(at url: URL) -> Bool {
        let folder = url.deletingLastPathComponent()
        guard let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return false }
        return max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0)) < 512 << 20
    }

    /// Iridium27.aar.sig, from beside the archive.
    fileprivate static func iridium27Signature() async throws -> Data {
        let url = Iridium27Download.signatureURL
        if url.isFileURL {
            guard let data = try? Data(contentsOf: url) else { throw Problem(message: "Iridium 27 has no signature beside it (\(url.lastPathComponent)), so it wasn't installed.") }
            return data
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: break
            case 404: throw Problem(message: "Iridium 27 isn't on GitHub where this Port looks for it. A newer Port may have it.")
            default: throw Problem(message: "GitHub didn't send Iridium 27's signature. Try again in a bit.")
            }
            return data
        } catch let problem as Problem { throw problem } catch {
            throw Problem(message: "Couldn't download Iridium 27. Check the internet connection and try again.")
        }
    }

    /// Made with Port's update key (scripts/dev/iridium27.sh sign): the same check as Port's own updates.
    nonisolated fileprivate static func verifyIridium27(_ archive: URL, signature: Data) throws {
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let publicKey = (Bundle.main.object(forInfoDictionaryKey: "PortUpdateKey") as? String).flatMap({ Data(base64Encoded: $0) }),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              let signature = Data(base64Encoded: text),
              let data = try? Data(contentsOf: archive, options: .mappedIfSafe),
              key.isValidSignature(signature, for: data) else {
            throw Problem(message: "The Iridium 27 download doesn't carry Port's signature, so it wasn't installed.")
        }
    }

    /// Downloads to Port's scratch folder, saying how far it has got.
    private func download(_ url: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let target = Paths.scratch.appendingPathComponent("Iridium27.aar")
        try? FileManager.default.removeItem(at: target)
        let box = DownloadTask()
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                if let task = box.task, task.countOfBytesExpectedToReceive > 0 { progress(Double(task.countOfBytesReceived) / Double(task.countOfBytesExpectedToReceive)) }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { watcher.cancel() }
        let expected = Iridium27Download.isTheRelease ? Iridium27Download.size : 0
        return try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: url) { file, response, error in
                if let error {
                    let code = (error as? URLError)?.code
                    let message = code == .cannotWriteToFile || code == .cannotCreateFile ? Self.noRoomMessage
                        : "Couldn't download Iridium 27 (\(error.localizedDescription)). Check the internet connection and try again."
                    return continuation.resume(throwing: Problem(message: message))
                }
                guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    let status = (response as? HTTPURLResponse)?.statusCode
                    return continuation.resume(throwing: Problem(message: status == 404 ? "Iridium 27 isn't on GitHub where this Port looks for it. A newer Port may have it."
                                                                 : "Couldn't download Iridium 27. Check the internet connection and try again."))
                }
                let got = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? -1
                if expected > 0, got != expected {
                    return continuation.resume(throwing: Problem(message: "The Iridium 27 download was cut short. Try again."))
                }
                do { try FileManager.default.moveItem(at: file, to: target); continuation.resume(returning: target) }
                catch { continuation.resume(throwing: Problem(message: Self.noRoomMessage)) }
            }
            box.task = task
            task.resume()
        }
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
        if EngineKind.active == .iridium27 { Steam.watchBrowserHelper(for: 25 * 60) }   // its first start is right after the update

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
            // Signed in by itself, with a login brought from Iridium 26: there is no sign-in window to wait for.
            if (try? String(contentsOf: Paths.steam.appendingPathComponent("logs/connection_log.txt"), encoding: .utf8))?.contains("[Logged On") == true { break }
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

private final class DownloadTask: @unchecked Sendable {
    var task: URLSessionDownloadTask?
}

/// Registry settings inside the cellar, applied by importing a .reg file: one Wine launch for
/// the lot, and no command-line quoting to get wrong (reg.exe mishandles the empty values used below).
enum WindowsSettings {
    /// Registry values for the cellar in use, from Port's own code (the move to Iridium 27).
    static func importSettings(_ sections: String) async throws { try await importRegistry(sections) }

    private static func importRegistry(_ sections: String) async throws {
        let file = Paths.scratch.appendingPathComponent("settings.reg")
        try ("REGEDIT4\n\n" + sections + "\n").write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        try await Engine.wine(["regedit", "/S", file.path])
        await Engine.waitUntilIdle()
    }

    /// Registry sections with values that must arrive exactly as they were, whatever text they hold (`RegistryMove`).
    /// regedit reads a REGEDIT4 file through the Windows code page; a Unicode file it reads as it is.
    static func importExactly(_ sections: String) async throws {
        let file = Paths.scratch.appendingPathComponent("moved.reg")
        var data = Data([0xFF, 0xFE])   // UTF-16, little end first: how regedit knows the file is Unicode
        data.append(("Windows Registry Editor Version 5.00\r\n\r\n" + sections + "\r\n").data(using: .utf16LittleEndian) ?? Data())
        try data.write(to: file, options: .atomic)
        defer { try? FileManager.default.removeItem(at: file) }
        try await Engine.wine(["regedit", "/S", file.path])
        await Engine.waitUntilIdle()
    }

    /// Steam's installer puts Steam in Windows' startup list. Wine starts what is there with the first program in the
    /// cellar, so any maintenance or game would bring Steam up on screen. Port starts Steam itself.
    static let noSteamAtStartup = #"""
        [HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run]
        "Steam"=-
        """#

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

    /// What Iridium 27's cellar needs beyond Steam's defaults.
    ///
    /// It has no Rosetta: Intel programs are translated inside Wine, by the library each of the first two names.
    /// 64-bit ones, Steam and nearly every game, by Apple's CrossArchitecture; 32-bit ones, which Apple's doesn't do
    /// (Steam's installer and overlay), by FEX. Without the first, Wine would pick FEX for both.
    ///
    /// Steam's browser helper draws in software. With the GPU flags Iridium 26 gives it (patch 0108 on Iridium 27),
    /// a fresh Steam on Wine 12 restarts its helper every ten seconds and never shows the sign-in window. With these
    /// flags present the patch adds none of its own. Software drawing goes through Vulkan, with the loader and
    /// SwiftShader Steam ships beside the helper; given Wine's loader it fails without end, writing hundreds of
    /// megabytes of log a minute. Everything else gets Wine's loader, so that a Windows one a game's installer leaves
    /// in the cellar can't load overlays that crash it (Iridium 26 says the same in its environment).
    ///
    /// Steam comes out of Windows' startup list (`noSteamAtStartup`). Iridium 26's cellar doesn't have it there.
    static func applyIridium27Defaults() async throws {
        try await importRegistry(#"""
        [HKEY_LOCAL_MACHINE\Software\Microsoft\Wow64\amd64]
        @="libcrossarchitecture.dll"

        [HKEY_LOCAL_MACHINE\Software\Microsoft\Wow64\x86]
        @="xtajit.dll"

        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\steamwebhelper.exe]
        "CommandLineAppend"="--no-sandbox --in-process-gpu --disable-gpu --disable-d3d11 --enable-unsafe-swiftshader --use-gl=angle --use-angle=swiftshader-webgl"

        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\steamwebhelper.exe\DllOverrides]
        "vulkan-1"="native"

        ; Rockstar's sign-in is a browser too, drawn in software through the Vulkan loader and SwiftShader that Social
        ; Club ships; with Wine's loader, which has no Vulkan here, Chromium has nothing to draw with and the
        ; launcher waits for a window that never comes.
        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\SocialClubHelper.exe\DllOverrides]
        "vulkan-1"="native"

        ; Rockstar's launcher on Wine's own Direct3D: without its worker thread. With it, the worker now and then
        ; sleeps through being woken, and the launcher waits for it for ever ("Connecting to Rockstar Games Services").
        [HKEY_CURRENT_USER\Software\Wine\AppDefaults\Launcher.exe\Direct3D]
        "csmt"=dword:00000000

        [HKEY_CURRENT_USER\Software\Wine\DllOverrides]
        "vulkan-1"="builtin"
        """# + "\n\n" + noSteamAtStartup)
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

    /// Whether Iridium 27's cellar names Apple's translator for 64-bit Intel programs, and has Steam out of Windows'
    /// startup list (`WindowsSettings.applyIridium27Defaults`). Steam's installer puts it there after the defaults
    /// are first applied, so the first start after setup takes it out again.
    static var hasIridium27Defaults: Bool {
        let user = Paths.cellar.appendingPathComponent("user.reg")
        return ((try? String(contentsOf: Paths.cellar.appendingPathComponent("system.reg"), encoding: .isoLatin1)) ?? "").contains("@=\"libcrossarchitecture.dll\"")
            && ((try? String(contentsOf: user, encoding: .isoLatin1)) ?? "").contains("\"vulkan-1\"=\"native\"")
            && !registryHas("Steam", section: #"[Software\\Microsoft\\Windows\\CurrentVersion\\Run]"#, in: user)
            && registryHas("vulkan-1", section: #"[Software\\Wine\\AppDefaults\\SocialClubHelper.exe\\DllOverrides]"#, in: user)
            && registryHas("csmt", section: #"[Software\\Wine\\AppDefaults\\Launcher.exe\\Direct3D]"#, in: user)
    }

    /// Whether a Wine registry file has a value by this name in one section.
    private static func registryHas(_ name: String, section: String, in file: URL) -> Bool {
        guard let text = try? String(contentsOf: file, encoding: .isoLatin1) else { return false }
        var inside = false
        for line in text.split(separator: "\n") {
            if line.hasPrefix("[") { inside = line.hasPrefix(section + " ") || line == section; continue }
            if inside, line.hasPrefix("\"\(name)\"=") { return true }
        }
        return false
    }

    /// Notes that the cellar is current with the installed engine.
    static func markCurrent() {
        try? engineIdentity?.write(to: Paths.engineMarker, atomically: true, encoding: .utf8)
    }

    /// An update to Port can bring a newer engine. It is unpacked beside the installed one and takes its place only
    /// once it is all there. Only while nothing runs on it.
    static func replaceOlderEngine() async {
        guard EngineKind.active == .iridium26 else { return }   // the engine inside the app is Iridium 26
        func version(_ file: URL?) -> String? { file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let archive = Paths.bundledEngine, let new = version(Paths.bundledEngineVersion), version(Paths.engineVersion) != new,
              FileManager.default.isExecutableFile(atPath: Paths.wine.path) else { return }   // setup installs the first one
        let files = FileManager.default, fresh = Paths.engine.appendingPathExtension("new"), old = Paths.engine.appendingPathExtension("old")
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

    /// Iridium 27 isn't in the app, so a newer one comes by download: when the installed engine is an older release than
    /// the one this Port expects (`Iridium27Download`), it is downloaded, checked against Port's signature and unpacked
    /// beside the installed one, as "Iridium 27.update", in the background. `replaceOlderIridium27` puts it in place.
    /// A development engine ("27 dev"), and a Port pointed at another archive (`iridium27.url`), are left alone.
    static func fetchNewerIridium27() async {
        let files = FileManager.default, engine = Paths.iridium27Engine, update = engine.appendingPathExtension("update")
        func version(_ folder: URL) -> String? {
            (try? String(contentsOf: folder.appendingPathComponent("version.txt"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard Iridium27Download.isTheRelease, EngineKind.iridium27IsPresent,
              let installed = version(engine), installed != Iridium27Download.version, !installed.contains("dev"),
              version(update) != Iridium27Download.version else { return }
        try? files.removeItem(at: update)
        let fresh = engine.appendingPathExtension("update-new"), archive = Paths.scratch.appendingPathComponent("Iridium27-update.aar")
        defer { try? files.removeItem(at: archive); try? files.removeItem(at: fresh) }
        do {
            let signature = try await SetupModel.iridium27Signature()
            let (file, response) = try await URLSession.shared.download(from: Iridium27Download.url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { try? files.removeItem(at: file); return }
            try? files.removeItem(at: archive)
            try files.createDirectory(at: Paths.scratch, withIntermediateDirectories: true)
            try files.moveItem(at: file, to: archive)
            let size = ((try? files.attributesOfItem(atPath: archive.path))?[.size] as? NSNumber)?.int64Value ?? -1
            guard Iridium27Download.size == 0 || size == Iridium27Download.size else { return }
            try await Task.detached { try SetupModel.verifyIridium27(archive, signature: signature) }.value
            try? files.removeItem(at: fresh)
            try files.createDirectory(at: fresh, withIntermediateDirectories: true)
            try await Shell.run("/usr/bin/aa", ["extract", "-d", fresh.path, "-i", archive.path], log: "setup.log")
            try? await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", fresh.path], log: "setup.log")
            // The signature covers the file, not what it says it is: an older release mustn't pass for this one.
            guard files.isExecutableFile(atPath: fresh.appendingPathComponent("bin/wine").path),
                  version(fresh) == Iridium27Download.version else { return }
            guard version(engine) != Iridium27Download.version else { return }   // another copy of Port was quicker
            try files.moveItem(at: fresh, to: update)
            Steam.note("port: Iridium \(Iridium27Download.version) is downloaded, and replaces Iridium \(installed) the next time Steam starts")
        } catch {
            Steam.note("port: Iridium \(Iridium27Download.version) couldn't be downloaded yet (\(error.localizedDescription)); Iridium \(installed) stays")
        }
    }

    /// The version of a newer engine that is here and takes over the next time Steam starts, if there is one.
    static func waitingEngine() -> String? {
        func version(_ file: URL?) -> String? { file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) }
        switch EngineKind.active {
        case .iridium26:
            guard Paths.bundledEngine != nil, Engine.isInstalled, let new = version(Paths.bundledEngineVersion), version(Paths.engineVersion) != new else { return nil }
            return new
        case .iridium27:
            let update = Paths.iridium27Engine.appendingPathExtension("update")
            guard FileManager.default.isExecutableFile(atPath: update.appendingPathComponent("bin/wine").path) else { return nil }
            let new = version(update.appendingPathComponent("version.txt"))
            return new == version(Paths.iridium27Engine.appendingPathComponent("version.txt")) ? nil : new
        }
    }

    /// Puts a newer Iridium 27 that `fetchNewerIridium27` downloaded in place of the installed one, only while nothing
    /// runs on it. The one it replaces is kept until the new one is there, and goes back if the move fails.
    static func replaceOlderIridium27() {
        let files = FileManager.default, engine = Paths.iridium27Engine
        let update = engine.appendingPathExtension("update"), old = engine.appendingPathExtension("old")
        guard files.isExecutableFile(atPath: update.appendingPathComponent("bin/wine").path), !EngineKind.iridium27.isRunning() else { return }
        try? files.removeItem(at: old)
        do {
            try files.moveItem(at: engine, to: old)
            do { try files.moveItem(at: update, to: engine) } catch { try files.moveItem(at: old, to: engine); throw error }
            try? files.removeItem(at: old)
        } catch {}   // the one that was there still works
    }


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
        guard EngineKind.active == .iridium26 else { return }   // Iridium 27's cellar is "port" from the start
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

    /// Wine points the Windows Documents, Downloads, Music, Pictures and Videos folders at the Mac's own (and Wine 12,
    /// for Iridium 27, the Desktop too, where installers leave their shortcuts on the Mac's desktop), so
    /// games would leave settings and saves in ~/Documents. Making them ordinary folders in the cellar keeps
    /// everything a game writes under Port's folder, where deleting Port's data removes it. Wine only makes
    /// the links when a folder is missing, so real folders stay. Files already written to the Mac's folders
    /// are not moved.
    private static func keepUserFoldersInside() {
        let files = FileManager.default
        let users = Paths.drive.appendingPathComponent("users")
        for user in (try? files.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            for name in ["Documents", "Downloads", "Music", "Pictures", "Videos", "Desktop", "Desktop/My Mac Desktop"] {
                let folder = user.appendingPathComponent(name)
                guard (try? files.destinationOfSymbolicLink(atPath: folder.path)) != nil else { continue }
                try? files.removeItem(at: folder)   // removes the link, not what it points to
                if !name.contains("/") { try? files.createDirectory(at: folder, withIntermediateDirectories: true) }
            }
        }
    }

    /// Moving to Iridium 27: everything a person would expect comes over from Iridium 26 once, and Iridium 26's folders
    /// are only read, so they stay exactly as they were, as the backup. Nothing is synced afterwards.
    /// - Installed games, including one waiting for an update, as APFS clones: no room and no time, and Iridium 27's
    ///   Steam fetches only the update. Each game's record goes last, so one cut short doesn't look installed.
    /// - Steam's account folders (playtime, settings, Cloud's local copies), its cached pictures, and the remembered
    ///   sign-in, so the same Steam opens signed in (the engine reads logins protected under the old user name too).
    /// - The Windows user's saves: Documents, Saved Games, and the game folders in AppData, not Steam's or Windows'.
    /// - Games' settings and progress in the Windows registry (`RegistryMove`), as Unity games keep them.
    /// What Iridium 27 already has is left alone, so a move that stopped half way can simply run again.
    static func moveFromIridium26(progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        let files = FileManager.default
        let old = Paths.cellar(for: .iridium26)
        let oldSteam = old.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        if files.fileExists(atPath: oldSteam.path) {
            try await bringGames(from: oldSteam.appendingPathComponent("steamapps"), progress: { await progress($0 * 0.7) })
            await progress(0.75)
            try await bringSteamData(from: oldSteam, cellar: old)
            await progress(0.85)
            try await bringSaves(from: old.appendingPathComponent("drive_c/users/port"))
        }
        await progress(0.95)
        try await bringRegistry(from: old)
        try "moved \(ISO8601DateFormatter().string(from: .now))\n".write(to: Paths.movedMarker, atomically: true, encoding: .utf8)
        await progress(1)
    }

    private static func bringGames(from: URL, progress: @escaping (Double) async -> Void) async throws {
        let files = FileManager.default
        let to = Paths.steam.appendingPathComponent("steamapps")
        try files.createDirectory(at: to.appendingPathComponent("common"), withIntermediateDirectories: true)
        let records = ((try? files.contentsOfDirectory(atPath: from.path)) ?? []).filter { $0.hasPrefix("appmanifest_") && $0.hasSuffix(".acf") }.sorted()
        for (index, record) in records.enumerated() {
            await progress(Double(index) / Double(max(records.count, 1)))
            guard !files.fileExists(atPath: to.appendingPathComponent(record).path),
                  let text = try? String(contentsOf: from.appendingPathComponent(record), encoding: .utf8),
                  let flags = value("StateFlags", in: text).flatMap({ Int($0) }), flags & 4 != 0,   // 4: installed
                  let folder = value("installdir", in: text), !folder.isEmpty, !folder.contains("/")
            else { continue }
            let source = from.appendingPathComponent("common").appendingPathComponent(folder)
            let target = to.appendingPathComponent("common").appendingPathComponent(folder)
            guard files.fileExists(atPath: source.path) else { continue }
            try? files.removeItem(at: target)   // left by an earlier try that didn't finish
            try await Shell.run("/bin/cp", ["-cRp", source.path, target.path], log: "setup.log")
            try files.copyItem(at: from.appendingPathComponent(record), to: to.appendingPathComponent(record))
        }
        // Workshop items go with their games.
        let workshop = from.appendingPathComponent("workshop"), workshopTarget = to.appendingPathComponent("workshop")
        if files.fileExists(atPath: workshop.path), !files.fileExists(atPath: workshopTarget.path) {
            try await Shell.run("/bin/cp", ["-cRp", workshop.path, workshopTarget.path], log: "setup.log")
        }
    }

    /// Steam's account folders, its pictures, and its remembered sign-in. Only into a Steam nobody has signed in to yet.
    private static func bringSteamData(from oldSteam: URL, cellar old: URL) async throws {
        let files = FileManager.default
        let userdata = Paths.steam.appendingPathComponent("userdata")
        guard !files.fileExists(atPath: userdata.path) else { return }   // already its own account; not mixed
        for part in ["userdata", "appcache/librarycache"] {
            let source = oldSteam.appendingPathComponent(part), target = Paths.steam.appendingPathComponent(part)
            guard files.fileExists(atPath: source.path) else { continue }
            try? files.removeItem(at: target)
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await Shell.run("/bin/cp", ["-cRp", source.path, target.path], log: "setup.log")
        }
        // The sign-in: who it was, and the token Steam keeps for "remember me".
        let config = Paths.steam.appendingPathComponent("config")
        try files.createDirectory(at: config, withIntermediateDirectories: true)
        for name in ["loginusers.vdf", "config.vdf"] {
            let source = oldSteam.appendingPathComponent("config/\(name)")
            guard files.fileExists(atPath: source.path) else { continue }
            try? files.removeItem(at: config.appendingPathComponent(name))
            try files.copyItem(at: source, to: config.appendingPathComponent(name))
        }
        let local = "drive_c/users/port/AppData/Local/Steam/local.vdf"
        if files.fileExists(atPath: old.appendingPathComponent(local).path) {
            let target = Paths.cellar.appendingPathComponent(local)
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? files.removeItem(at: target)
            try files.copyItem(at: old.appendingPathComponent(local), to: target)
        }
        // Steam ties the token to the account it auto-logs in and to the machine's identity, both in the registry.
        let user = registryValue("AutoLoginUser", section: #"[Software\\Valve\\Steam]"#, in: old.appendingPathComponent("user.reg"))
        let machine = registryValue("MachineGuid", section: #"[Software\\Microsoft\\Cryptography]"#, in: old.appendingPathComponent("system.reg"))
        var sections: [String] = []
        if let user { sections.append("[HKEY_CURRENT_USER\\Software\\Valve\\Steam]\n\"AutoLoginUser\"=\"\(user)\"") }
        if let machine { sections.append("[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Cryptography]\n\"MachineGuid\"=\"\(machine)\"") }
        if !sections.isEmpty { try await WindowsSettings.importSettings(sections.joined(separator: "\n\n")) }
    }

    /// A string value from a Wine registry file, in one section: "AutoLoginUser"="name". Only plain names are taken.
    private static func registryValue(_ name: String, section: String, in file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        var inside = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("[") { inside = line.hasPrefix(section); continue }
            guard inside, line.hasPrefix("\"\(name)\"=\"") else { continue }
            let value = line.dropFirst(name.count + 4).dropLast()   // "Name"="value"
            return value.allSatisfy({ $0.isLetter || $0.isNumber || "-_.@".contains($0) }) && !value.isEmpty ? String(value) : nil
        }
        return nil
    }

    /// Where games keep saves and settings. Each folder comes over unless Iridium 27 has one by that name already.
    private static func bringSaves(from oldUser: URL) async throws {
        let files = FileManager.default
        let user = Paths.drive.appendingPathComponent("users/port")
        // Windows' and Steam's own folders stay with each engine: they belong to that Wine and that Steam.
        let skipped: Set<String> = ["Microsoft", "Temp", "Steam", "CEF", "Packages", "Programs", "Application Data", "History", "Temporary Internet Files"]
        for place in ["Documents", "Saved Games", "AppData/Roaming", "AppData/Local", "AppData/LocalLow"] {
            let source = oldUser.appendingPathComponent(place), target = user.appendingPathComponent(place)
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: source.path, isDirectory: &isFolder), isFolder.boolValue,
                  (try? files.destinationOfSymbolicLink(atPath: source.path)) == nil else { continue }
            try files.createDirectory(at: target, withIntermediateDirectories: true)
            for name in (try? files.contentsOfDirectory(atPath: source.path)) ?? [] where !skipped.contains(name) && !name.hasPrefix(".") {
                let item = source.appendingPathComponent(name)
                var itemIsFolder: ObjCBool = false
                // In AppData only folders: loose files there are Steam's leftovers, not saves.
                guard files.fileExists(atPath: item.path, isDirectory: &itemIsFolder), itemIsFolder.boolValue || !place.hasPrefix("AppData"),
                      !files.fileExists(atPath: target.appendingPathComponent(name).path) else { continue }
                try await Shell.run("/bin/cp", ["-cRp", item.path, target.appendingPathComponent(name).path], log: "setup.log")
            }
        }
    }

    /// Games' keys from Iridium 26's registry, each one only if Iridium 27 doesn't have it yet, so a game already
    /// played on Iridium 27 keeps its newer progress. Steam's installer has just run, so Steam also comes out of
    /// Windows' startup list here.
    private static func bringRegistry(from old: URL) async throws {
        let present = RegistryMove.keys(in: wineRegistry(Paths.cellar.appendingPathComponent("user.reg")))
        let sections = RegistryMove.gameSections(from: wineRegistry(old.appendingPathComponent("user.reg")), except: present)
        try await WindowsSettings.importExactly((sections + [WindowsSettings.noSteamAtStartup]).joined(separator: "\r\n\r\n"))
    }

    /// A Wine registry file's text. Wine writes UTF-8 (only in names and text it doesn't escape); anything else is read byte for byte.
    private static func wineRegistry(_ file: URL) -> String {
        (try? String(contentsOf: file, encoding: .utf8)) ?? (try? String(contentsOf: file, encoding: .isoLatin1)) ?? ""
    }

    /// A value from one of Steam's records: "installdir"		"Deadlock".
    private static func value(_ key: String, in record: String) -> String? {
        for line in record.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            if parts.count >= 4, parts[1].caseInsensitiveCompare(key) == .orderedSame { return String(parts[3]) }
        }
        return nil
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
