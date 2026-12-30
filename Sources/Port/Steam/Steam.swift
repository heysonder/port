import Foundation
import os

/// Talking to the Windows Steam client.
enum Steam {
    static let installerURL = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!

    /// True once someone has signed in. Until then Steam has to be allowed to show its sign-in window.
    static var hasSignedIn: Bool { FileManager.default.fileExists(atPath: Paths.steamLogin.path) }

    /// Starts Steam, or hands the arguments to the Steam that is already running.
    /// - Parameter newSession: true when this call starts Steam, which also starts a new log.
    static func run(_ arguments: [String], frameRateCounter: Bool, frameRateStyle: FrameRateStyle, recordsFreezes: Bool, fullScreen: FullScreen, renderScale: Double = 1, session: String? = nil, newSession: Bool) throws {
        let kind = EngineKind.active
        // Port keeps Steam's windows hidden either way; see `EngineKind.startsSteamSilently`.
        let arguments = kind.startsSteamSilently ? arguments : arguments.filter { $0 != "-silent" }
        // The log says which engine wrote it, once there is more than one.
        if newSession, kind != .iridium26 { try? "port: \(kind.title), \(Paths.engine.path)\n".write(to: Paths.logs.appendingPathComponent("steam.log"), atomically: true, encoding: .utf8) }
        let steam = Shell.process(Paths.wine, ["steam.exe"] + arguments,
                                  environment: Engine.environment(frameRateCounter: frameRateCounter, frameRateStyle: frameRateStyle, recordsFreezes: recordsFreezes, fullScreen: fullScreen, renderScale: renderScale, session: session),
                                  directory: Paths.steam, log: "steam.log", freshLog: newSession && kind == .iridium26)
        try steam.run()
        if newSession, kind == .iridium27 { watchBrowserHelper() }
    }

    /// On Iridium 27, Steam's browser helper now and then gets stuck as it starts, most often the first time after a
    /// new engine is installed: it sits at full speed on one core and never starts a process of its own, and after a
    /// minute or two Steam says "Steamwebhelper is not responding". A healthy helper starts its network process
    /// within a second, and Steam starts a new helper by itself a few seconds after one ends, which then comes up as
    /// it should. So a helper that has started nothing after 15 seconds is ended, at most three times, and nobody
    /// sees the question. Only while Steam is starting: once a helper has started its own processes, this stops.
    /// - Parameter seconds: how long to keep watching; setup's Steam first spends minutes updating itself.
    static func watchBrowserHelper(for seconds: TimeInterval = 180) {
        Task.detached(priority: .utility) {
            let start = Date()
            var firstSeen: [Int32: Date] = [:], ended = 0
            while Date().timeIntervalSince(start) < seconds, ended < 3 {
                try? await Task.sleep(for: .seconds(2))
                let snapshot = Engine.snapshot()
                guard snapshot.isRunning else { return }
                let helpers = snapshot.programs.filter { Engine.Snapshot.program(of: $0.command).hasSuffix("\\steamwebhelper.exe") }
                if helpers.contains(where: { $0.command.contains(" --type=") }) { return }   // up and running
                let mains = helpers.map(\.pid)
                firstSeen = firstSeen.filter { mains.contains($0.key) }
                for pid in mains {
                    let seen = firstSeen[pid] ?? Date()
                    firstSeen[pid] = seen
                    guard Date().timeIntervalSince(seen) >= 15 else { continue }
                    kill(pid, SIGKILL)
                    firstSeen[pid] = nil
                    ended += 1
                    note("port: Steam's browser helper was stuck starting, so it was ended for Steam to start it again")
                }
            }
        }
    }

    /// The helper can get stuck after it has started its processes too. It then sits at full speed on one core, Steam's
    /// windows stop being drawn, and after a minute Steam's log says it is "killing unresponsive browser", which
    /// doesn't bring it back. A launch made meanwhile waits at a step that Steam's own window answers by itself, and
    /// to Port that wait looks like a question for the player.
    ///
    /// A helper that has been that busy for some seconds is ended, when either a launch is waiting that way or
    /// Steam's log has just said the helper is unresponsive. Busy alone isn't enough: a store page with a film on it
    /// is busy too. Steam starts a new helper by itself. At most three times in a session.
    /// - Returns: true for a little while after ending one, when a waiting launch is no question yet.
    static func endFrozenHelper(_ snapshot: Engine.Snapshot, launchIsWaiting: Bool, now: Date = Date()) -> Bool {
        frozenHelper.withLock { state in
            if state.session != snapshot.server { state = FrozenHelper(session: snapshot.server) }
            guard snapshot.isRunning else { return false }
            let mains = snapshot.programs.filter {
                Engine.Snapshot.program(of: $0.command).hasSuffix("\\steamwebhelper.exe") && !$0.command.contains(" --type=")
            }.map(\.pid)
            state.busySince = state.busySince.filter { mains.contains($0.key) }
            for pid in mains {
                let use = Double(Shell.output("/bin/ps", ["-o", "%cpu=", "-p", String(pid)]).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                if use >= 85 { state.busySince[pid] = state.busySince[pid] ?? now } else { state.busySince[pid] = nil }
            }
            let inGrace = state.ended.map { now.timeIntervalSince($0) < 25 } ?? false
            guard !inGrace, state.count < 3, let stuck = state.busySince.first(where: { now.timeIntervalSince($0.value) >= 6 })?.key,
                  launchIsWaiting || saidUnresponsive(within: 90, now: now) else { return inGrace }
            kill(stuck, SIGKILL)
            state.busySince[stuck] = nil; state.ended = now; state.count += 1
            note("port: Steam's browser helper had stopped answering, so it was ended for Steam to start it again")
            return true
        }
    }

    private struct FrozenHelper { var session: Int32?; var busySince: [Int32: Date] = [:]; var ended: Date?; var count = 0 }
    private static let frozenHelper = OSAllocatedUnfairLock(initialState: FrozenHelper())

    /// Whether Steam's log of its browser helper has said lately that it killed a page for not responding.
    private static func saidUnresponsive(within seconds: TimeInterval, now: Date) -> Bool {
        guard let log = recentLog("webhelper.txt"),
              let line = log.split(whereSeparator: \.isNewline).last(where: { $0.contains("killing unresponsive browser") }),
              let time = logTime.date(from: String(line.dropFirst().prefix(19))) else { return false }
        return now.timeIntervalSince(time) < seconds
    }

    /// Steam's windows are to stay out of sight from now on, even as Steam orders them in; Iridium 27's add-on looks
    /// at the file each time. A new file each time: one whose windows were asked back (a click on Steam's Dock icon)
    /// stays let go, however often it is renewed.
    static func holdWindowsBack() {
        try? backStamp.write(to: Paths.steamStaysBack, options: .atomic)
    }

    /// Steam's windows are still to stay out of sight. The add-on takes a file not renewed for two minutes for one
    /// left behind by a Port that quit, so it is renewed while this holds: written over where it is, since a new
    /// file would count again after a click on Steam's Dock icon.
    static func stillHoldWindowsBack() {
        guard let file = try? FileHandle(forWritingTo: Paths.steamStaysBack) else { return }
        defer { try? file.close() }
        try? file.write(contentsOf: backStamp)
    }

    /// What the file says: how many seconds the Mac has been awake since it started, always as many digits. That
    /// clock stands still while the Mac sleeps, so a file renewed just before a night's sleep is still new in the
    /// morning. By the file's date it was hours old as the Mac woke, the add-on let Steam go before Port could
    /// renew it, and a Steam with a window to show was in plain sight: seen after a restart that reopened Port,
    /// when the Mac slept while Steam was still starting.
    private static var backStamp: Data {
        Data(String(format: "%020llu\n", clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1_000_000_000).utf8)
    }

    /// Steam's windows can be seen again.
    static func letWindowsBe() {
        try? FileManager.default.removeItem(at: Paths.steamStaysBack)
    }

    /// A line in steam.log, beside what the engine writes there.
    static func note(_ line: String) {
        guard let file = try? FileHandle(forWritingTo: Paths.logs.appendingPathComponent("steam.log")) else { return }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: Data((line + "\n").utf8))
    }

    /// The launches that have stopped at a question in one of Steam's windows, such as which cloud save to keep.
    /// - Parameter launches: each game's app ID and when Steam was asked to start it.
    static func launchesAwaitingAnswer(_ launches: [Int: Date]) -> Set<Int> {
        guard !launches.isEmpty, let log = recentLog() else { return [] }
        return Set(launches.filter { isAwaitingAnswer($0.key, since: $0.value, log: log) }.keys)
    }

    /// The launches Steam has taken up: it has logged a step of each since being asked. A Steam that has been
    /// running a long while, through the Mac sleeping, can let a request to start a game go by without a word.
    /// - Parameter launches: each game's app ID and when Steam was asked to start it.
    static func launchesHeard(_ launches: [Int: Date]) -> Set<Int> {
        guard !launches.isEmpty else { return [] }
        guard let log = recentLog() else { return Set(launches.keys) }   // no log to go by: assume it heard
        return Set(launches.filter { wasHeard($0.key, since: $0.value, log: log) }.keys)
    }

    static func wasHeard(_ id: Int, since start: Date, log: String) -> Bool {
        guard let line = log.split(whereSeparator: \.isNewline).last(where: { $0.contains("GameAction [AppID \(id),") }),
              let time = logTime.date(from: String(line.dropFirst().prefix(19))) else { return false }
        return time >= start.addingTimeInterval(-2)
    }

    /// Whether the running Steam has been signed out by the same account signing in somewhere else, which Steam for Mac
    /// on this Mac does as it starts. Steam stays signed out after that until it is started again: cloud saves don't
    /// sync, and games find no Steam to connect to.
    /// - Parameter start: when the running Steam was started, if Port knows. The log goes on from one Steam to the next,
    ///   and one that is still signing in has nothing newer in it than how the last one ended.
    static func wasSignedOutElsewhere(since start: Date?) -> Bool {
        recentLog("connection_log.txt").map { isSignedOutElsewhere(since: start, log: $0) } ?? false
    }

    /// Told from the last sign-in or sign-out in Steam's connection log.
    static func isSignedOutElsewhere(since start: Date?, log: String) -> Bool {
        let last = log.split(whereSeparator: \.isNewline).last { $0.contains("RecvMsgClientLoggedOff(") || $0.contains("RecvMsgClientLogOnResponse(") }
        guard let last, last.contains("RecvMsgClientLoggedOff("), last.contains("Session Replaced") else { return false }
        guard let start else { return true }
        return logTime.date(from: String(last.dropFirst().prefix(19))).map { $0 >= start.addingTimeInterval(-2) } ?? false
    }

    private static func recentLog(_ name: String = "console_log.txt") -> String? {
        guard let file = try? FileHandle(forReadingFrom: Paths.steam.appendingPathComponent("logs/\(name)")) else { return nil }
        defer { try? file.close() }
        let end = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: end > 65536 ? end - 65536 : 0)
        return String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
    }

    private static var logTime: DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format
    }

    /// Steam logs each step of a launch. It "waits for the user" for a moment in every launch and then carries on by
    /// itself, so only a wait that has lasted a few seconds is a question.
    static func isAwaitingAnswer(_ id: Int, since start: Date, log: String, now: Date = Date()) -> Bool {
        guard let line = log.split(whereSeparator: \.isNewline).last(where: { $0.contains("GameAction [AppID \(id),") }),
              line.contains("waiting for user response") else { return false }
        guard let time = logTime.date(from: String(line.dropFirst().prefix(19))) else { return false }
        return time >= start.addingTimeInterval(-2) && now.timeIntervalSince(time) > (cloudQuestion(in: line) != nil ? 0 : 5)
    }

    /// The question about cloud saves that a line of Steam's log says a launch has stopped at, if it does.
    private static func cloudQuestion(in line: some StringProtocol) -> SteamDoor.CloudQuestion? {
        guard line.contains("waiting for user response") else { return nil }
        return SteamDoor.CloudQuestion.allCases.first { line.contains("SynchronizingCloud \"\($0.rawValue)\"") }
    }

    /// Of the launches waiting for an answer, the ones stopped at a question about cloud saves, and which.
    static func launchesWithCloudQuestion(_ launches: [Int: Date]) -> [Int: SteamDoor.CloudQuestion] {
        guard !launches.isEmpty, let log = recentLog() else { return [:] }
        var found: [Int: SteamDoor.CloudQuestion] = [:]
        for (id, start) in launches {
            guard let line = log.split(whereSeparator: \.isNewline).last(where: { $0.contains("GameAction [AppID \(id),") }),
                  let question = cloudQuestion(in: line), let time = logTime.date(from: String(line.dropFirst().prefix(19))),
                  time >= start.addingTimeInterval(-2) else { continue }
            found[id] = question
        }
        return found
    }

    /// When a game's saves were last changed on this Mac and in Steam Cloud, from the record Steam keeps of each
    /// file. Only the files that differ count; nil where the record doesn't say.
    static func saveTimes(of game: Int) -> (mac: Date?, cloud: Date?) {
        let users = (try? FileManager.default.contentsOfDirectory(at: Paths.steam.appendingPathComponent("userdata"), includingPropertiesForKeys: nil)) ?? []
        var mac = 0.0, cloud = 0.0
        for user in users {
            guard let record = try? String(contentsOf: user.appendingPathComponent("\(game)/remotecache.vdf"), encoding: .utf8) else { continue }
            var here: Double?
            for line in record.split(whereSeparator: \.isNewline) {
                let parts = line.split(separator: "\"").filter { !$0.allSatisfy(\.isWhitespace) }
                guard parts.count == 2, let value = Double(parts[1]) else { continue }
                if parts[0] == "localtime" { here = value }
                if parts[0] == "remotetime", let local = here, local != value { mac = max(mac, local); cloud = max(cloud, value); here = nil }
            }
        }
        return (mac > 0 ? Date(timeIntervalSince1970: mac) : nil, cloud > 0 ? Date(timeIntervalSince1970: cloud) : nil)
    }

    /// Accepts "4121170" or any store link containing /app/4121170.
    static func appID(from input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Int(text) { return id }
        guard let match = text.range(of: #"app/(\d+)"#, options: .regularExpression) else { return nil }
        return Int(text[match].dropFirst(4))
    }
}
