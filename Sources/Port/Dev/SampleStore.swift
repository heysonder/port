import SwiftUI

/// A made-up second store for `Snapshot`, so that what appears with one can be looked at without an account.
@MainActor
final class SampleStore: GameStore {
    let kind: StoreKind
    /// With a launcher of its own, as Battle.net has.
    let program: StoreProgram?
    let shelf: any StoreShelf = Shelf()
    let account: String? = "player"
    let isLoading = false
    var tell: (String) -> Void = { _ in }

    init(withLauncher: Bool = false) {
        kind = withLauncher ? .battleNet : .epic
        program = withLauncher ? StoreProgram(folders: [], main: "", isReady: { _ in false }) : nil
    }

    static let launcherGames = [
        Game(id: StoreKind.battleNet.numbers!.lowerBound + 1, name: "Sample Dungeon", folder: Paths.steam, sizeOnDisk: 86_000_000_000, stateFlags: 4, bytesToDownload: 0, bytesDownloaded: 0),
        Game(id: StoreKind.battleNet.numbers!.lowerBound + 2, name: "Sample Arena", folder: Paths.steam, sizeOnDisk: 0, stateFlags: 1026, bytesToDownload: 50_000_000_000, bytesDownloaded: 19_000_000_000),
    ]
    private static let first = StoreKind.epic.numbers!.lowerBound

    static let games = [
        Game(id: first + 1, name: "Sample Racer", folder: Paths.steam, sizeOnDisk: 24_000_000_000, stateFlags: 4, bytesToDownload: 0, bytesDownloaded: 0),
        Game(id: first + 2, name: "Sample Quest", folder: Paths.steam, sizeOnDisk: 0, stateFlags: 1026, bytesToDownload: 24_000_000_000, bytesDownloaded: 9_100_000_000),
        Game(id: first + 3, name: "Fortress Night", folder: Paths.steam, sizeOnDisk: 30_000_000_000, stateFlags: 4, bytesToDownload: 0, bytesDownloaded: 0),
    ]
    var owned: [OwnedGame] { program != nil ? [] : SampleStore.games.map { OwnedGame(id: $0.id, name: $0.name, folder: $0.name, size: 0, poster: nil) } }

    private struct Shelf: StoreShelf {
        func installed() -> [Game] { [] }
        func record(of id: Int) -> StoreRecord? { StoreRecord(summary: "A game that isn't there, for looking at the page of one.", developer: "Nobody") }
        func program(of id: Int) -> URL? { nil }
        func cantRun(_ name: String) -> Bool { name == "Fortress Night" }
        func warning(about game: Game) -> StoreWarning? { cantRun(game.name) ? StoreWarning(title: "This one can't run in Port", detail: "Its anti-cheat is made for Windows alone, and the game stops without it.") : nil }
        var ownFolders: [URL] { [] }
        func stopWork() {}
    }

    func start() {}
    func quit() {}
    func load() async {}
    func signInView(done: @escaping () -> Void) -> AnyView { AnyView(Color.white) }
    func disconnect() async {}
    func games(with installed: [Game]) -> [Game] { installed }
    func install(_ id: Int, besides taken: [String]) {}
    func setPaused(_ paused: Bool, _ id: Int) {}
    func remove(_ game: Game) async throws {}
    func launch(_ game: Game) async throws -> StoreLaunch { throw CancellationError() }
}
