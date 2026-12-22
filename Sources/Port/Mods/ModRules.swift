import Foundation

/// A mod in a game's folder.
struct Mod: Identifiable, Hashable, Sendable {
    /// What its game's rules know it by.
    let id: String
    let name: String
    let size: Int64
    var isOn: Bool
    /// What there is to say about it besides its size.
    var detail: String?
    /// False for one that Port can turn off and remove, but couldn't put back.
    var canAddAgain = true
    /// False for one whose name isn't Port's to keep.
    var canRename = true
}

/// How one game takes mods: which files, where they go, and what has to be told about them. Games have nothing in
/// common here, so each has rules of its own. A game that only
/// wants files in the right folder is a line in `PlacedMods.all`; any other is a new type, and a line in `ModGames`.
///
/// Everything here reads and writes files and is meant to be called off the main thread, with the game closed.
protocol ModRules: Sendable {
    /// Steam's number for the game.
    var game: Int { get }
    /// What can be added, for the person choosing a file.
    var accepts: String { get }
    /// The endings of the files that can be added by themselves, besides archives and folders.
    var kinds: Set<String> { get }
    /// What GameBanana's 1-click links for the game begin with (`ModLink`). Also listed in Info.plist.
    var linkScheme: String? { get }
    /// `folder` is the game's install folder, in each of these.
    func mods(in folder: URL) -> [Mod]
    /// Adds what is in a file the person downloaded, or in a folder it was unpacked to.
    /// - Parameter name: what the mod is called, if that is known; otherwise it is made out from the file.
    func add(_ file: URL, named name: String?, to folder: URL) throws
    func turn(_ mod: Mod, on: Bool, in folder: URL) throws
    func remove(_ mod: Mod, from folder: URL) throws
    /// Changes what Port calls it. Its files keep their names, which the game goes by.
    func rename(_ mod: Mod, to name: String, in folder: URL) throws
    /// An update of the game can undo what makes it look for mods. Puts that back, if any that Port added are on.
    func mend(_ folder: URL) throws
}

enum ModGames {
    private static let all: [any ModRules] = [DeadlockMods()] + PlacedMods.all

    /// Nil for a game Port has no rules for.
    static func rules(for game: Int) -> (any ModRules)? { all.first { $0.game == game } }
    static func rules(forLink scheme: String) -> (any ModRules)? { all.first { $0.linkScheme == scheme } }
}

/// Why a mod couldn't be added or changed, in words for the person who tried.
struct ModProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
