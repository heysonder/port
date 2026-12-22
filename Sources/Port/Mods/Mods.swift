import Foundation
import Observation

/// The mods of the games Port has rules for, and the changes the window offers to make to them.
@MainActor @Observable
final class Mods {
    /// What each game has, once it has been looked at.
    private(set) var found: [Int: [Mod]] = [:]
    /// The game whose mods are being changed.
    private(set) var changing: Int?
    /// How much of a mod has arrived from GameBanana, from 0 to 1.
    private(set) var arriving: Double?
    /// What went wrong with the last change, shown where it was made.
    var problem: String?

    static func areKnown(for game: Int) -> Bool { ModGames.rules(for: game) != nil }

    /// A few words for the game's page.
    func summary(for game: Int) -> String? {
        guard Self.areKnown(for: game), let mods = found[game] else { return nil }
        let on = mods.filter(\.isOn).count
        return mods.isEmpty ? "None" : on == mods.count ? "\(on) on" : "\(on) of \(mods.count) on"
    }

    func look(at game: Game) async {
        guard let rules = ModGames.rules(for: game.id) else { return }
        found[game.id] = await Task.detached { rules.mods(in: game.folder) }.value
    }

    /// Adds each file, going on to the next when one can't be.
    func add(_ files: [URL], named name: String? = nil, to game: Game) async {
        await change(game) { rules in
            var problems: [String] = []
            for file in files { do { try rules.add(file, named: name, to: game.folder) } catch { problems.append(error.localizedDescription) } }
            if !problems.isEmpty { throw ModProblem(problems.joined(separator: "\n")) }
        }
    }

    func turn(_ mod: Mod, on: Bool, in game: Game) async { await change(game) { try $0.turn(mod, on: on, in: game.folder) } }
    func remove(_ mod: Mod, from game: Game) async { await change(game) { try $0.remove(mod, from: game.folder) } }

    /// Does nothing when the name is empty or the one it has.
    func rename(_ mod: Mod, to name: String, in game: Game) async {
        let name = Self.tidy(name)
        guard !name.isEmpty, name != mod.name else { return }
        await change(game) { try $0.rename(mod, to: name, in: game.folder) }
    }

    /// One line, of a length that a list can show.
    nonisolated static func tidy(_ name: String) -> String {
        String(name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(100)).trimmingCharacters(in: .whitespaces)
    }

    private func change(_ game: Game, _ work: @escaping @Sendable (any ModRules) throws -> Void) async {
        guard let rules = ModGames.rules(for: game.id) else { return }
        while changing != nil { try? await Task.sleep(for: .milliseconds(200)) }   // one after the other
        changing = game.id
        problem = nil
        problem = await Task.detached { () -> String? in
            do { try work(rules); return nil } catch { return error.localizedDescription }
        }.value
        await look(at: game)
        changing = nil
    }

    /// Nil when it couldn't be had, with `problem` saying why.
    func fetch(_ link: ModLink) async -> GameBanana.Download? {
        while arriving != nil { try? await Task.sleep(for: .milliseconds(200)) }
        (arriving, problem) = (0, nil)
        defer { arriving = nil }
        do {
            return try await GameBanana.fetch(link) { done in Task { @MainActor in if self.arriving != nil { self.arriving = done } } }
        } catch {
            problem = "The mod couldn’t be downloaded. \(error.localizedDescription)"
            return nil
        }
    }

    /// Puts back what an update of a game undid. Called with the games that are on this Mac and at rest, each time Port
    /// looks at them, so it has to be quick: it reads two small files of a game that has mods.
    func mend(_ games: [Game]) async {
        guard changing == nil else { return }
        for game in games {
            guard let rules = ModGames.rules(for: game.id) else { continue }
            await Task.detached(priority: .utility) { try? rules.mend(game.folder) }.value
        }
    }
}
