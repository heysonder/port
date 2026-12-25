import CryptoKit
import Foundation

extension Paths {
    static var epic: URL { StoreKind.epic.folder! }
    /// Where its games are installed. The engine and its add-on know a game by the folder it has under steamapps\common,
    /// for its name in the Dock, its icon, its play rating and MetalFX, so these have the same two folders above them.
    static var epicGames: URL { epic.appendingPathComponent("Games/steamapps/common", isDirectory: true) }
}

/// Legendary, the program that talks to Epic Games: it signs in, lists the account's games, and downloads and updates
/// them. It is free software by its own authors (GPL 3), it isn't part of the app, and Port changes nothing in it: the
/// first time it is needed, Port downloads the build its authors publish into its own folder and runs it from there.
enum EpicProgram {
    static let version = "0.21.1"
    private static let address = URL(string: "https://github.com/derrod/legendary/releases/download/0.21.1/legendary_macOS_arm64")!
    /// Of exactly that file. A newer version means changing all three.
    private static let checksum = "d87978321dba9cb731fab40c72f0a30bed55baca8b5341ab21024c5733cd837e"

    static var folder: URL { Paths.epic.appendingPathComponent("Program", isDirectory: true) }
    private static var file: URL { folder.appendingPathComponent("legendary-\(version)") }
    /// Its settings, the login Epic gave it, and its records of what is installed. Without being told, it would keep
    /// these in ~/.config, and share them with any other Legendary on this Mac.
    static var config: URL { Paths.epic.appendingPathComponent("Config", isDirectory: true) }

    static var isHere: Bool { FileManager.default.isExecutableFile(atPath: file.path) }

    // MARK: Getting it

    /// One download, however many things find it missing at once.
    private actor Fetcher {
        private var work: Task<Void, Error>?

        func fetch() async throws {
            if EpicProgram.isHere { return }
            if let work { return try await work.value }
            let task = Task { try await EpicProgram.download() }
            work = task
            defer { work = nil }
            try await task.value
        }
    }
    private static let fetcher = Fetcher()

    static func fetch() async throws { try await fetcher.fetch() }

    private static func download() async throws {
        let (arrived, response): (URL, URLResponse)
        do { (arrived, response) = try await URLSession.shared.download(from: address) } catch { throw EpicProblem.offline }
        let files = FileManager.default
        defer { try? files.removeItem(at: arrived) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw EpicProblem.offline }
        guard try matches(arrived) else { throw EpicProblem.damaged }
        try? files.removeItem(at: folder)   // an earlier version
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: arrived.path)
        try files.moveItem(at: arrived, to: file)
    }

    static func matches(_ file: URL) throws -> Bool {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined() == checksum
    }

    // MARK: Running it

    struct Output {
        let code: Int32
        /// What was asked for, as JSON.
        let answer: Data
        /// What it said about its work, and why it failed if it did.
        let log: String
    }

    /// Runs one command to its end. What it says goes in epic.log, but never the arguments, which can be a login.
    /// - Parameter heard: each line it says about its work, as it says it.
    static func run(_ arguments: [String], heard: (@Sendable (String) -> Void)? = nil) async throws -> Output {
        try await fetch()
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        var environment = ProcessInfo.processInfo.environment
        environment["LEGENDARY_CONFIG_PATH"] = config.path
        let process = Shell.process(file, arguments, environment: environment)
        let answers = Pipe(), words = Pipe()
        (process.standardOutput, process.standardError) = (answers, words)
        try process.run()
        // Both at once: the list of a large library is more than a pipe holds, and it would wait to be read forever.
        async let answer = Task.detached { answers.fileHandleForReading.readDataToEndOfFile() }.value
        async let log = Task.detached { () -> String in
            var all = "", rest = Data()
            func take(_ line: Data) {
                let line = String(decoding: line, as: UTF8.self)
                all += line + "\n"
                heard?(line)
            }
            while case let part = words.fileHandleForReading.availableData, !part.isEmpty {
                rest += part
                while let end = rest.firstIndex(of: 0x0A) { take(rest[rest.startIndex..<end]); rest = Data(rest[rest.index(after: end)...]) }
            }
            if !rest.isEmpty { take(rest) }
            return all
        }.value
        let output = await (answer, log)
        await Task.detached { process.waitUntilExit() }.value
        note(output.1)
        return Output(code: process.terminationStatus, answer: output.0, log: output.1)
    }

    /// Kept beside the other logs, without the lines that only count a download's progress.
    private static func note(_ log: String) {
        let lines = log.split(separator: "\n").filter { !$0.hasPrefix("[DLManager] INFO: ") }
        guard !lines.isEmpty else { return }
        let file = Paths.logs.appendingPathComponent("epic.log"), text = Data((lines.joined(separator: "\n") + "\n").utf8)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        if size < 1 << 20, let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: text)
        } else { try? text.write(to: file) }
    }

    /// Its processes: a download is one that waits, one that manages and a dozen or more that work.
    private static func processes() -> [Int32] {
        Shell.output("/bin/ps", ["-axo", "pid=,command="]).split(separator: "\n").compactMap { line in
            let line = line.drop { $0 == " " }
            guard let space = line.firstIndex(of: " "), line[line.index(after: space)...].hasPrefix(file.path) else { return nil }
            return Int32(line[..<space])
        }
    }

    /// Stops whatever it is doing. Every one of its processes has to hear it: told alone, the first one leaves the
    /// others behind, working on nothing at full speed. A download that is stopped goes on from there the next time.
    static func stop() {
        guard isHere else { return }
        processes().forEach { kill($0, SIGINT) }
        for _ in 0..<30 {
            if processes().isEmpty { return }
            usleep(100_000)
        }
        processes().forEach { kill($0, SIGKILL) }
    }
}

/// Why something with Epic Games didn't work, in words for the person who tried.
enum EpicProblem: LocalizedError, Equatable {
    case offline, signedOut, damaged
    /// Epic wants something accepted on its website first, such as new terms.
    case needsWebsite
    case noRoom(needed: String, free: String)
    /// The game is only sold there, and comes from another company's own app.
    case otherApp
    /// Another copy of the program is at work on the games.
    case busy
    case outOfDate
    case other

    var errorDescription: String? {
        switch self {
        case .offline: "Epic Games can't be reached right now."
        case .signedOut: "Sign in to Epic Games again in Settings, under Accounts."
        case .damaged: "What Port needs for Epic Games didn't arrive whole. Try again later."
        case .needsWebsite: "Epic Games has something for you to accept first. Sign in at epicgames.com, then try again."
        case .noRoom(let needed, let free): "It needs \(needed), and this Mac has \(free) free."
        case .otherApp: "It comes through another company's app, which Port can't install."
        case .busy: "Another download is still finishing."
        case .outOfDate: "It has to be updated first."
        case .other: "Epic Games didn't say why."
        }
    }

    /// What the program's words come down to. It exits as if all were well after some of these, so they are looked for
    /// whatever its exit code.
    init(in output: EpicProgram.Output) {
        let said = output.log + String(decoding: output.answer, as: UTF8.self)
        func says(_ texts: String...) -> Bool { texts.contains { said.contains($0) } }
        if let match = said.firstMatch(of: /Not enough available disk space! ([\d.]+) GiB < ([\d.]+) GiB/), let free = Double(match.1), let needed = Double(match.2) {
            let size = { (gigabytes: Double) in ByteCountFormatter.string(fromByteCount: Int64(gigabytes * 1_073_741_824), countStyle: .file) }
            self = .noRoom(needed: size(needed), free: size(free))
        } else if says("corrective_action_required", "open the following URL to take action") { self = .needsWebsite }
        else if says("HTTP request for login failed", "ConnectionError", "Max retries exceeded", "NameResolutionError", "ReadTimeout", "ConnectTimeout") { self = .offline }
        else if says("No saved credentials", "Please login again", "Login failed", "Log in failed", "Login attempt failed", "InvalidCredentialsError") { self = .signedOut }
        else if says("Failed to acquire installed data lock") { self = .busy }
        else if says("Game is out of date") { self = .outOfDate }
        else if says("via a third-party store", "requires installation via Uplay") { self = .otherApp }
        else { self = .other }
    }
}
