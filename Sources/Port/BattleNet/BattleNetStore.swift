import Observation
import SwiftUI

/// Battle.net in Port. The launcher does the work: it signs in, installs and updates in its own window, and starts the
/// games. Port installs it, opens it, reads what it has installed, and asks it to start a game. There is one of these
/// only while Battle.net is connected, or being connected.
@MainActor @Observable
final class BattleNetStore: GameStore {
    let kind = StoreKind.battleNet
    let shelf: any StoreShelf = BattleNetShelf()
    /// Who is signed in is Battle.net's own business. This only says whether it is there, on the engine in use.
    var account: String? { BattleNetProgram.isHere ? "Battle.net" : nil }
    var status: String? { BattleNetProgram.isHere ? "Connected. Games are installed in its own window" : "Not installed on \(EngineKind.active.title)" }
    /// The account's games can't be listed: only Battle.net itself is told.
    let owned: [OwnedGame] = []
    let isLoading = false
    @ObservationIgnored var tell: (String) -> Void = { _ in }

    func start() {}
    func quit() {}
    func load() async {}
    func signInView(done: @escaping () -> Void) -> AnyView { AnyView(BattleNetSignIn(done: done)) }

    /// Closes it. It stays installed, with its games, its record of them and its login, as it was.
    func disconnect() async { await Task.detached { BattleNetProgram.stop() }.value; BattleNetLinks.remove() }

    func games(with installed: [Game]) -> [Game] { installed }
    func install(_ id: Int, besides taken: [String]) {}   // in its own window
    func setPaused(_ paused: Bool, _ id: Int) {}
    func remove(_ game: Game) async throws { throw BattleNetProblem.notFound }   // `removal` does it

    func launch(_ game: Game) async throws -> StoreLaunch {
        guard BattleNetProgram.isHere else { throw BattleNetProblem.notInstalled }
        guard let install = BattleNetLibrary.install(game.id) else { throw BattleNetProblem.notFound }
        return try BattleNetProgram.launch(install)
    }

    // MARK: The launcher

    let program: StoreProgram? = BattleNetProgram.processes
    func opening() throws -> StoreLaunch { try BattleNetProgram.opening() }
    func removal(of game: Game) throws -> StoreLaunch? {
        guard let install = BattleNetLibrary.install(game.id) else { throw BattleNetProblem.notFound }
        return try BattleNetProgram.removal(of: install)
    }
}

private struct BattleNetShelf: StoreShelf {
    func installed() -> [Game] { BattleNetLibrary.games() }
    /// Battle.net leaves no text or pictures of a game behind. Its page has the icon from the game's own program.
    func record(of id: Int) -> StoreRecord? { nil }
    func program(of id: Int) -> URL? { BattleNetLibrary.install(id).flatMap(BattleNetLibrary.program) }
    func cantRun(_ name: String) -> Bool { BattleNetProduct.cantRun(name) }
    func warning(about game: Game) -> StoreWarning? { BattleNetProduct.warning(about: game.name) }
    var ownFolders: [URL] { [] }   // all of it is in the cellar
    func stopWork() {}   // it goes with the engine
}
