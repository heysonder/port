import Foundation

/// Talking to the Windows Steam client.
enum Steam {
    static let installerURL = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!

    /// True once someone has signed in. Until then Steam has to be allowed to show its sign-in window.
    static var hasSignedIn: Bool { FileManager.default.fileExists(atPath: Paths.steamLogin.path) }

    /// Starts Steam, or hands the arguments to the Steam that is already running.
    /// - Parameter newSession: true when this call starts Steam, which also starts a new log.
    static func run(_ arguments: [String], frameRateCounter: Bool, recordsFreezes: Bool, fullScreen: FullScreen, renderScale: Double = 1, session: String? = nil, newSession: Bool) throws {
        let steam = Shell.process(Paths.wine, ["steam.exe"] + arguments,
                                  environment: Engine.environment(frameRateCounter: frameRateCounter, recordsFreezes: recordsFreezes, fullScreen: fullScreen, renderScale: renderScale, session: session),
                                  directory: Paths.steam, log: "steam.log", freshLog: newSession)
        try steam.run()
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

    private static func recentLog() -> String? {
        guard let file = try? FileHandle(forReadingFrom: Paths.steam.appendingPathComponent("logs/console_log.txt")) else { return nil }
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
        return time >= start.addingTimeInterval(-2) && now.timeIntervalSince(time) > (line.contains(saveConflictMark) ? 0 : 5)
    }

    /// How Steam's log names a launch that has stopped because the save here and the one in Steam Cloud disagree.
    private static let saveConflictMark = "SynchronizingCloud \"cloudconflict\""

    /// Of the launches waiting for an answer, the ones waiting to be told which save to keep.
    static func launchesWithSaveConflict(_ launches: [Int: Date]) -> Set<Int> {
        guard !launches.isEmpty, let log = recentLog() else { return [] }
        return Set(launches.filter { id, start in
            guard let line = log.split(whereSeparator: \.isNewline).last(where: { $0.contains("GameAction [AppID \(id),") }),
                  line.contains(saveConflictMark), let time = logTime.date(from: String(line.dropFirst().prefix(19))) else { return false }
            return time >= start.addingTimeInterval(-2)
        }.keys)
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
