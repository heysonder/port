import Observation
import SwiftUI

/// A store besides Steam. Everything Port does with one goes through here, so that the rest of the app knows nothing
/// of any store in particular, and a store that isn't connected isn't there at all: no object, no files, no requests.
///
/// To add one: a case in `StoreKind`, a class that does this in a folder of its own, and its line in `Stores.make`.
@MainActor
protocol GameStore: AnyObject {
    var kind: StoreKind { get }
    var shelf: any StoreShelf { get }
    /// The name on the account that is signed in. A connected store can be without one, when it has ended the login.
    var account: String? { get }
    /// The account's games.
    var owned: [OwnedGame] { get }
    var isLoading: Bool { get }
    /// Hears what went wrong with work that nobody is waiting for.
    var tell: (String) -> Void { get set }

    /// Port has opened, and the store is connected.
    func start()
    /// Port is quitting.
    func quit()
    /// Fetches the account's games, if it has been a while.
    func load() async
    /// The store's own sign-in page. Calls `done` once someone has signed in.
    func signInView(done: @escaping () -> Void) -> AnyView
    /// Signs out, and clears away what isn't an installed game.
    func disconnect() async

    /// The games as found on this Mac, with what is being downloaded among them.
    func games(with installed: [Game]) -> [Game]
    /// - Parameter taken: the folder names of the games from other stores. A game is known by its folder's name as it
    ///   runs, so the same game from two stores needs two.
    func install(_ id: Int, besides taken: [String])
    func setPaused(_ paused: Bool, _ id: Int)
    /// Takes a game off this Mac, or calls off its download.
    func remove(_ game: Game) async throws
    /// What to start a game with. Updates it first when the store asks for that.
    func launch(_ game: Game) async throws -> StoreLaunch

    // MARK: Only for a store whose own launcher has to run

    /// How to tell its launcher among what is running. Nil for a store that has none, and then none of the rest is asked.
    var program: StoreProgram? { get }
    /// What starts the launcher, or brings up its window when it is running.
    func opening() throws -> StoreLaunch
    /// The store's own uninstaller for a game, in place of `remove`.
    func removal(of game: Game) throws -> StoreLaunch?
    /// What Settings says of a connected store, in place of who is signed in.
    var status: String? { get }
}

extension GameStore {
    var program: StoreProgram? { nil }
    func opening() throws -> StoreLaunch { throw CancellationError() }
    func removal(of game: Game) throws -> StoreLaunch? { nil }
    var status: String? { nil }
}

/// A store's own launcher, as it shows among the engine's programs.
struct StoreProgram: Sendable {
    typealias Running = [(pid: Int32, command: String)]
    /// Where it and its helpers run from, as Windows sees it, in small letters and with a backslash at the end.
    let folders: [String]
    /// The launcher itself. A helper that is left over doesn't make it running.
    let main: String
    /// Whether these processes of its are far enough along to be asked to start a game.
    let isReady: @Sendable (Running) -> Bool

    private func own(_ snapshot: Engine.Snapshot) -> Running {
        snapshot.programs.filter { program in
            let command = program.command.lowercased()
            return folders.contains { command.hasPrefix($0) }
        }
    }

    func processes(in snapshot: Engine.Snapshot) -> [Int32] { own(snapshot).map(\.pid) }
    func isRunning(in snapshot: Engine.Snapshot) -> Bool {
        own(snapshot).contains { Engine.Snapshot.program(of: $0.command).hasSuffix("\\" + main) }
    }
    func isReady(in snapshot: Engine.Snapshot) -> Bool { isRunning(in: snapshot) && isReady(own(snapshot)) }

    /// Ends it and its helpers, and waits for that. Not for the main thread.
    func stop() {
        processes(in: Engine.snapshot()).forEach { kill($0, SIGTERM) }
        for _ in 0..<30 {
            if processes(in: Engine.snapshot()).isEmpty { return }
            usleep(100_000)
        }
        processes(in: Engine.snapshot()).forEach { kill($0, SIGKILL) }
    }
}

/// What a store knows about its games without asking anyone. The picture, icon and library code works off the main
/// thread and has only a game's number to go by, so this part can be used from anywhere.
protocol StoreShelf: Sendable {
    func installed() -> [Game]
    func record(of id: Int) -> StoreRecord?
    /// The program that starts an installed game, for the icon inside it.
    func program(of id: Int) -> URL?
    /// Known not to run here, by its name.
    func cantRun(_ name: String) -> Bool
    /// Why a game may not run, for its page.
    func warning(about game: Game) -> StoreWarning?
    /// What Port keeps for the store besides the games, for the Storage page.
    var ownFolders: [URL] { get }
    /// Ends whatever the store's programs are doing, and waits for that.
    func stopWork()
}

extension Game {
    /// Known not to run here. Port only knows it of other stores' games; Steam's are always worth a try.
    var cantRun: Bool { Stores.shelf(for: id)?.cantRun(name) == true }
}

/// What a store says about a game.
struct StoreRecord {
    var summary: String?
    var developer: String?
    var poster: URL?
    var banner: URL?
    var logo: URL?
}

struct StoreWarning {
    let title: String
    let detail: String
}

/// The program that starts a game, and what it has to be told. The player's and Port's arguments go in the middle.
struct StoreLaunch: Equatable {
    let program: URL
    let directory: URL
    var first: [String] = []
    var last: [String] = []
    /// False when the program is the store's launcher, which has no use for what is meant for the game.
    var takesArguments = true
    /// What it needs besides what every game gets, and DLLs to do without or to prefer ("name=d").
    var environment: [String: String] = [:]
    var overrides: String?
    var log = "game.log"

    func arguments(adding more: [String]) -> [String] { first + (takesArguments ? more : []) + last }

    /// Z: is the whole Mac, in either engine's cellar. What is in the cellar itself goes by its place on C:, where a
    /// program expects to find itself.
    static func windowsPath(_ path: String) -> String {
        let drive = Paths.drive.path + "/", isInside = path.hasPrefix(drive)
        return (isInside ? "C:\\" + path.dropFirst(drive.count) : "Z:" + path).replacingOccurrences(of: "/", with: "\\")
    }
}

/// The stores that are connected. Which they are is kept in a file that is only there once one has been; looking for
/// that file is all this does for someone who only has Steam.
@MainActor @Observable
final class Stores {
    private(set) var connected: [any GameStore] = []
    @ObservationIgnored var tell: (String) -> Void = { _ in }
    @ObservationIgnored private var hasOpened = false

    /// A store that is about to be connected. Connecting it is up to whether someone signs in.
    func make(_ kind: StoreKind) -> (any GameStore)? {
        switch kind {
        case .steam: nil
        case .epic: EpicStore()
        case .battleNet: BattleNetStore()
        }
    }

    func open() {
        guard !hasOpened else { return }
        hasOpened = true
        guard let data = try? Data(contentsOf: Paths.stores), let kinds = try? JSONDecoder().decode([String].self, from: data) else { return }
        for store in kinds.compactMap(StoreKind.init).compactMap(make) { add(store) }
    }

    func connect(_ store: any GameStore) {
        guard self.store(store.kind) == nil else { return }
        add(store)
        save()
    }

    /// For a snapshot: as if it were connected, with nothing written down.
    func preview(_ store: any GameStore) { add(store) }

    func disconnect(_ store: any GameStore) async {
        connected.removeAll { $0.kind == store.kind }
        Self.lock.withLock { Self.shelves[store.kind] = nil }
        save()
        await store.disconnect()
    }

    private func add(_ store: any GameStore) {
        store.tell = { [weak self] in self?.tell($0) }
        Self.lock.withLock { Self.shelves[store.kind] = store.shelf }
        connected.append(store)
        store.start()
    }

    private func save() {
        if connected.isEmpty { try? FileManager.default.removeItem(at: Paths.stores); return }
        try? JSONEncoder().encode(connected.map(\.kind.rawValue)).write(to: Paths.stores, options: .atomic)
    }

    func store(_ kind: StoreKind) -> (any GameStore)? { connected.first { $0.kind == kind } }
    func store(of game: Int) -> (any GameStore)? { connected.isEmpty ? nil : store(StoreKind(of: game)) }

    /// One of them needs its own launcher.
    var hasLauncher: Bool { connected.contains { $0.program != nil } }

    func games(with installed: [Game]) -> [Game] {
        connected.reduce(installed) { $1.games(with: $0) }
    }

    // MARK: From anywhere

    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static var shelves: [StoreKind: any StoreShelf] = [:]

    nonisolated private static var all: [any StoreShelf] { lock.withLock { Array(shelves.values) } }
    nonisolated static func shelf(for game: Int) -> (any StoreShelf)? {
        let kind = StoreKind(of: game)
        return kind == .steam ? nil : lock.withLock { shelves[kind] }
    }
    nonisolated static func record(of game: Int) -> StoreRecord? { shelf(for: game)?.record(of: game) }
    nonisolated static func installed() -> [Game] { all.flatMap { $0.installed() } }
    nonisolated static var ownFolders: [URL] { all.flatMap(\.ownFolders) }
    nonisolated static func stopWork() { all.forEach { $0.stopWork() } }
}
