import Foundation
import Observation
import SwiftUI

/// Epic Games in Port: the account, its games, and what is being downloaded. `EpicProgram` does the talking. There is
/// one of these only while Epic Games is connected, or being connected.
@MainActor @Observable
final class EpicStore: GameStore {
    let kind = StoreKind.epic
    let shelf: any StoreShelf = EpicShelf()
    /// The name on the account that is signed in.
    private(set) var account: String?
    /// The account's games, as last fetched.
    private(set) var owned: [OwnedGame] = []
    /// The list is on its way.
    private(set) var isLoading = false
    /// What is being downloaded or updated, or waits for its turn. One at a time: the first.
    private(set) var downloads: [Download] = []
    /// Hears what went wrong with a download, which nobody is waiting for.
    @ObservationIgnored var tell: (String) -> Void = { _ in }

    var isSignedIn: Bool { account != nil }
    private var listed: Date?
    private var worker: Task<Void, Never>?

    struct Download: Codable, Equatable {
        let app: String
        let name: String
        let folder: String
        var isUpdate = false
        var isPaused = false
        /// How much there is to download in all, and how much of that has come.
        var size: Int64 = 0
        var done: Int64 = 0
        /// What was left when it was last taken up, which is all that the program counts from then on.
        var left: Int64 = 0

        var id: Int { EpicLibrary.numbers.number(for: app) }

        init(_ game: EpicGame, folder: String? = nil, isUpdate: Bool = false) {
            (app, name, self.folder, self.isUpdate) = (game.app, game.name, folder ?? game.folder, isUpdate)
        }
    }

    // MARK: As Port opens and quits

    /// Kept so that a download goes on when Port is opened again, as Steam's do.
    nonisolated private static var downloadsFile: URL { Paths.epic.appendingPathComponent("Downloads.json") }

    /// Takes up where Port left off.
    func start() {
        account = Self.savedAccount()
        guard isSignedIn else { return }
        owned = EpicLibrary.games.map(\.owned)
        downloads = (try? Data(contentsOf: Self.downloadsFile)).flatMap { try? JSONDecoder().decode([Download].self, from: $0) } ?? []
        Task {
            if !downloads.isEmpty { await Task.detached { EpicProgram.stop() }.value }   // one that a crashed Port left behind
            work()
            await load()
        }
    }

    /// Port is quitting. Nothing would show or stop a download then, so it waits until Port is back.
    func quit() {
        worker?.cancel()
        save()
        if worker != nil { EpicProgram.stop() }
    }

    private func save() {
        if downloads.isEmpty { try? FileManager.default.removeItem(at: Self.downloadsFile); return }
        try? FileManager.default.createDirectory(at: Paths.epic, withIntermediateDirectories: true)
        try? JSONEncoder().encode(downloads).write(to: Self.downloadsFile, options: .atomic)
    }

    // MARK: The account

    /// The program keeps the login Epic gave it in this file, and takes the file away on signing out. Port reads the
    /// account's name from it and nothing else.
    private static func savedAccount() -> String? {
        guard let data = try? Data(contentsOf: EpicProgram.config.appendingPathComponent("user.json")),
              let user = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], user["account_id"] is String else { return nil }
        return user["displayName"] as? String ?? "Signed in"
    }

    /// Epic's own login page. It ends on a page that holds a code, good for one sign-in (`code(in:)`).
    static let signInPage: URL = {
        var redirect = URLComponents(string: "https://www.epicgames.com/id/api/redirect")!
        // The number of Epic's own launcher, which the program signs in as.
        redirect.queryItems = [URLQueryItem(name: "clientId", value: "34a02cf8f4414e29b15921876da36f9a"), URLQueryItem(name: "responseType", value: "code")]
        var page = URLComponents(string: "https://www.epicgames.com/id/login")!
        page.percentEncodedQuery = "redirectUrl=" + redirect.string!.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        return page.url!
    }()

    static func isCodePage(_ url: URL?) -> Bool { url?.host == "www.epicgames.com" && url?.path == "/id/api/redirect" }

    /// The code on the page that Epic's login ends on. Only that page is ever read.
    static func code(in page: String) -> String? {
        let answer = (try? JSONSerialization.jsonObject(with: Data(page.utf8))) as? [String: Any]
        return (answer?["authorizationCode"] as? String).flatMap { code in !code.isEmpty && code.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? code : nil }
    }

    func signIn(with code: String) async throws {
        let output = try await EpicProgram.run(["auth", "--code", code])
        account = Self.savedAccount()
        guard isSignedIn else {
            let problem = EpicProblem(in: output)
            throw problem == .signedOut ? .other : problem   // "sign in again" is no help to someone who just did
        }
        Task { await load() }
    }

    func signInView(done: @escaping () -> Void) -> AnyView { AnyView(EpicSignIn(store: self, done: done)) }

    /// Signs out and clears away what Port keeps for Epic Games. The installed games stay where they are, with the
    /// record of them, so that connecting again finds them; without any, nothing at all is left.
    func disconnect() async {
        let files = FileManager.default, halfDone = downloads.filter { !$0.isUpdate && EpicLibrary.install($0.app) == nil }
        worker?.cancel()
        (downloads, owned, account, listed) = ([], [], nil, nil)
        EpicLibrary.forget()
        await Task.detached {
            EpicProgram.stop()
            // The login is the first of these and nothing else.
            for place in [EpicProgram.config.appendingPathComponent("user.json"), EpicProgram.folder, Self.downloadsFile] + halfDone.map({ Paths.epicGames.appendingPathComponent($0.folder) }) {
                try? files.removeItem(at: place)
            }
            // Asked of the folder itself and not of the record, which might not be readable.
            let left = (try? files.contentsOfDirectory(at: Paths.epicGames, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            if left.isEmpty { try? files.removeItem(at: Paths.epic) }
        }.value
    }

    // MARK: The library

    /// Fetches the account's games. Asked again after an hour, as the store's rows are.
    func load() async {
        guard isSignedIn, !isLoading, listed.map({ Date().timeIntervalSince($0) > 3600 }) ?? true else { return }
        isLoading = true
        defer { isLoading = false }
        guard let output = try? await EpicProgram.run(["list", "--platform", "Windows", "--json"]) else { return }
        guard output.code == 0, let games = await Task.detached(operation: { EpicLibrary.read(output.answer) }).value else {
            account = Self.savedAccount()   // gone when Epic no longer takes the login
            return
        }
        guard isSignedIn else { return }   // signed out meanwhile
        listed = Date()
        EpicLibrary.keep(games)
        owned = games.map(\.owned)
    }

    /// The installed games with what is being downloaded among them, in the words Steam's records use.
    func games(with installed: [Game]) -> [Game] {
        guard !downloads.isEmpty else { return installed }
        var games = installed
        let current = downloads.first { !$0.isPaused }
        for download in downloads {
            if let index = games.firstIndex(where: { $0.id == download.id }) {
                let game = games[index]
                // Waiting for its turn, an installed game can be played as it is.
                guard download == current else { continue }
                games[index] = Game(id: game.id, name: game.name, folder: game.folder, sizeOnDisk: game.sizeOnDisk, stateFlags: 4 | 1024, bytesToDownload: download.size, bytesDownloaded: download.done)
            } else {
                games.append(Game(id: download.id, name: download.name, folder: Paths.epicGames.appendingPathComponent(download.folder, isDirectory: true),
                                  sizeOnDisk: 0, stateFlags: 1026 | (download.isPaused ? 512 : 0), bytesToDownload: download.size, bytesDownloaded: download.done))
            }
        }
        return games.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Downloads

    /// - Parameter taken: the folder names of the games from other stores. A game is known by its folder's name as it
    ///   runs, so the same game from two stores needs two.
    func install(_ id: Int, besides taken: [String]) {
        guard let game = EpicLibrary.game(id), !downloads.contains(where: { $0.app == game.app }) else { return }
        let isTaken = taken.contains { $0.localizedCaseInsensitiveCompare(game.folder) == .orderedSame }
        downloads.append(Download(game, folder: isTaken ? "\(game.folder) (Epic Games)" : nil))
        save()
        work()
    }

    private func work() {
        guard worker == nil, downloads.contains(where: { !$0.isPaused }) else { return }
        worker = Task {
            while !Task.isCancelled, let download = downloads.first(where: { !$0.isPaused }) {
                let problem = await carryOut(download)
                guard !Task.isCancelled else { break }
                guard let index = downloads.firstIndex(where: { $0.app == download.app }), !downloads[index].isPaused else { continue }   // called off, or paused
                if problem == .offline || problem == .busy {   // it goes on by itself once that has passed
                    try? await Task.sleep(for: .seconds(30))
                    continue
                }
                downloads.remove(at: index)
                save()
                if let problem { tell("Couldn't \(download.isUpdate ? "update" : "install") \(download.name). \(problem.localizedDescription)") }
            }
            worker = nil
            if !Task.isCancelled { work() }   // for one asked for as this ended
        }
    }

    private func carryOut(_ download: Download) async -> EpicProblem? {
        let app = download.app
        do {
            if !download.isUpdate, let old = EpicLibrary.install(app), !FileManager.default.fileExists(atPath: old.folder.path) {
                _ = try await EpicProgram.run(["-y", "uninstall", app])   // its files were thrown away by hand, and the record of it wasn't
            }
            try FileManager.default.createDirectory(at: Paths.epicGames, withIntermediateDirectories: true)
            // Without --skip-sdl it would ask which parts of a game to install, and wait for an answer.
            let place = download.isUpdate ? ["--update-only"] : ["--base-path", Paths.epicGames.path, "--game-folder", download.folder]
            let output = try await EpicProgram.run(["-y", "install", app, "--platform", "Windows", "--skip-sdl"] + place) { line in
                guard let news = EpicProgress(line) else { return }
                Task { @MainActor in self.hear(news, about: app) }
            }
            // It can end as if all were well when it wasn't, so what counts is the record it leaves.
            guard output.code == 0, let here = EpicLibrary.install(app), FileManager.default.fileExists(atPath: here.folder.path) else { return EpicProblem(in: output) }
            return output.log.contains("Installation failed after") ? EpicProblem(in: output) : nil
        } catch let problem as EpicProblem { return problem } catch { return .other }
    }

    private func hear(_ news: EpicProgress, about app: String) {
        guard let index = downloads.firstIndex(where: { $0.app == app }) else { return }
        switch news {
        case .size(let bytes):
            downloads[index].left = bytes
            downloads[index].size = max(bytes, downloads[index].size)   // the first time it is all of it, and later what is left
            downloads[index].done = downloads[index].size - bytes
        case .done(let fraction):
            downloads[index].done = downloads[index].size - Int64(Double(downloads[index].left) * (1 - fraction))
        }
    }

    /// Pauses a game's download, or goes on with it.
    func setPaused(_ paused: Bool, _ id: Int) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        let wasCurrent = downloads.first { !$0.isPaused }?.id == id
        downloads[index].isPaused = paused
        save()
        if paused, wasCurrent { Task.detached { EpicProgram.stop() } }   // and the next one's turn comes
        work()
    }

    /// Updates a game and waits until that is done.
    private func update(_ install: EpicInstall) async throws {
        guard let game = EpicLibrary.games.first(where: { $0.app == install.app }) else { throw EpicProblem.outOfDate }
        if let index = downloads.firstIndex(where: { $0.app == install.app }) {
            downloads[index].isPaused = false
            if index > 1 { downloads.insert(downloads.remove(at: index), at: 1) }
        } else {
            downloads.insert(Download(game, isUpdate: true), at: downloads.isEmpty ? 0 : 1)   // before the others that wait
        }
        save()
        work()
        while downloads.contains(where: { $0.app == install.app }) {
            try await Task.sleep(for: .milliseconds(500))
        }
        guard let now = EpicLibrary.install(install.app), now.version != install.version else { throw EpicProblem.outOfDate }
    }

    /// Takes a game off this Mac, or calls off its download.
    func remove(_ game: Game) async throws {
        guard let app = EpicLibrary.numbers.name(for: game.id) else { return }
        if let index = downloads.firstIndex(where: { $0.app == app }) {
            let wasCurrent = downloads.first { !$0.isPaused }?.app == app
            downloads.remove(at: index)
            save()
            if wasCurrent { await Task.detached { EpicProgram.stop() }.value }   // and the next one's turn comes
        }
        if EpicLibrary.install(app) != nil {
            let output = try await EpicProgram.run(["-y", "uninstall", app])
            guard EpicLibrary.install(app) == nil else { throw EpicProblem(in: output) }
        }
        // What the game made for itself, and what there was of a download that was called off. Only ever a folder of Port's.
        let folder = game.folder.standardizedFileURL
        guard folder.deletingLastPathComponent().path == Paths.epicGames.standardizedFileURL.path else { return }
        try await Task.detached {
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            try? FileManager.default.removeItem(at: EpicProgram.config.appendingPathComponent("tmp/\(app).resume"))
        }.value
    }

    // MARK: Playing

    /// What a game is started with. It holds a pass for one start that Epic gave for it, so it is asked for each time.
    func launch(_ game: Game) async throws -> StoreLaunch {
        guard isSignedIn else { throw EpicProblem.signedOut }
        guard let app = EpicLibrary.numbers.name(for: game.id), let install = EpicLibrary.install(app) else { throw EpicProblem.other }
        // Epic's own launcher tells the game the language; without it the game would be told English.
        let command = ["launch", app, "--json", "--no-wine", "--language", Locale.current.language.languageCode?.identifier ?? "en"]
        func ask(_ more: [String] = []) async throws -> StoreLaunch {
            let output = try await EpicProgram.run(command + more)
            guard output.code == 0, let launch = StoreLaunch(epic: output.answer, for: game.name) else { throw EpicProblem(in: output) }
            return launch
        }
        do {
            return try await ask()
        } catch EpicProblem.outOfDate {
            try await update(install)
            return try await ask(["--skip-version-check"])
        } catch EpicProblem.offline where install.runsOffline {
            return try await ask(["--offline"])
        }
    }
}

/// A line about a download that says something new.
enum EpicProgress: Equatable {
    case size(Int64)
    case done(Double)

    /// "[cli] INFO: Download size: 247.00 MiB (Compression savings: 60.5%)", once, and then every second
    /// "[DLManager] INFO: = Progress: 29.28% (231/789), Running for 00:00:02, ETA: 00:00:04".
    init?(_ line: String) {
        if let match = line.firstMatch(of: /= Progress: ([\d.]+)%/), let percent = Double(match.1) {
            self = .done(min(1, max(0, percent / 100)))
        } else if let match = line.firstMatch(of: /Download size: ([\d.]+) MiB/), let size = Double(match.1) {
            self = .size(Int64(size * 1_048_576))
        } else { return nil }
    }
}

extension StoreLaunch {
    /// Reads what `legendary launch --json` prints.
    init?(epic data: Data, for name: String) {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let folder = json["game_directory"] as? String, folder.hasPrefix("/"),
              let file = json["game_executable"] as? String, !file.isEmpty else { return nil }
        program = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(file)
        directory = (json["working_directory"] as? String).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? program.deletingLastPathComponent()
        // Split up already, but with the quotation marks still in them that kept them together.
        first = (json["game_parameters"] as? [String] ?? []).map { $0.replacingOccurrences(of: "\"", with: "") } + (json["user_parameters"] as? [String] ?? [])
            + (name.hasPrefix("Grand Theft Auto V") ? ["-nobattleye"] : [])   // as for Steam's (`Game.launchArguments`)
        // Epic's own: who is playing, and the pass for this start. One can name a file, which the game looks for as
        // Windows would.
        last = (json["egl_parameters"] as? [String] ?? []).map { argument in
            guard let start = argument.range(of: "-epicovt=/") else { return argument }
            return "-epicovt=" + Self.windowsPath("/" + argument[start.upperBound...])
        }
    }
}
