import Foundation

/// Where a game was bought, and so who installs it, updates it and says what it is.
///
/// A game's number says which store it is from. Steam's own numbers are far below the ranges here; a store that knows
/// its games by something other than a number gets a range, and gives each game a number in it (`StoreNumbers`). So
/// everything that is kept or looked up by a game's number (its poster, icon, rating, shortcut, identity in macOS) works
/// for every store, and whatever only has a number can ask whether Steam knows it before it asks Steam. The numbers
/// stay positive in 32 bits, which is how the add-on reads them (engine/companion/identity.m).
enum StoreKind: String, CaseIterable, Codable {
    case steam, epic
    case battleNet = "battlenet"

    init(of game: Int) { self = Self.allCases.first { $0.numbers?.contains(game) == true } ?? .steam }

    /// Nil for Steam, whose numbers are its own.
    var numbers: ClosedRange<Int>? {
        switch self {
        case .steam: nil
        case .epic: 0x4000_0000...0x4FFF_FFFF
        case .battleNet: 0x5000_0000...0x5FFF_FFFF
        }
    }

    var title: String {
        switch self {
        case .steam: "Steam"
        case .epic: "Epic Games"
        case .battleNet: "Battle.net"
        }
    }

    /// What connecting it means, for the Accounts page.
    var detail: String {
        switch self {
        case .steam: ""
        case .epic: "Your Epic library, with no Epic launcher"
        case .battleNet: "Blizzard's games. Battle.net is installed and opens when it is needed"
        }
    }

    /// Where Port keeps everything of a store's: its games, and what is needed to sign in, list and download them.
    /// Beside the cellars and not in one, so that both engines play the same copy of a game. Steam has its cellars, and so does Battle.net.
    var folder: URL? {
        switch self {
        case .steam, .battleNet: nil
        case .epic: Paths.home.appendingPathComponent("Epic", isDirectory: true)
        }
    }
}

extension Game {
    var store: StoreKind { StoreKind(of: id) }
}

extension OwnedGame {
    var store: StoreKind { StoreKind(of: id) }
}

/// The numbers given to the games of a store that names them in letters. A game's number is worked out from its name,
/// so it is the same on every Mac and after signing out and in again. Two names that come to the same number are told
/// apart by the list, which is why it is kept, and why nothing is ever taken off it.
final class StoreNumbers: @unchecked Sendable {   // everything it keeps is behind the lock
    private let store: StoreKind
    private let file: URL
    private let lock = NSLock()
    private var known: [String: Int]?

    init(_ store: StoreKind, keptIn file: URL) { (self.store, self.file) = (store, file) }

    func number(for name: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        var list = known ?? read()
        known = list
        if let number = list[name] { return number }
        let range = store.numbers ?? 0...Int(Int32.max), taken = Set(list.values)
        var number = Self.place(of: name, in: range)
        while taken.contains(number) { number = number == range.upperBound ? range.lowerBound : number + 1 }
        list[name] = number
        known = list
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: file, options: .atomic)
        return number
    }

    func name(for number: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        let list = known ?? read()
        known = list
        return list.first { $0.value == number }?.key
    }

    private func read() -> [String: Int] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
    }

    /// FNV-1a, folded into the range. Swift's own hash is different each time a program runs.
    static func place(of name: String, in range: ClosedRange<Int>) -> Int {
        var hash: UInt64 = 14695981039346656037
        for byte in name.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return range.lowerBound + Int((hash ^ hash >> 32) % UInt64(range.count))
    }
}

/// When games from stores other than Steam were played, a line for each time. Steam keeps such a record of its own games.
enum PlayLog {
    private static let lock = NSLock()

    static func add(_ game: Int, from start: Date, to end: Date) {
        guard end.timeIntervalSince(start) >= 1 else { return }
        lock.lock(); defer { lock.unlock() }
        let line = Data("\(game)\t\(Int(start.timeIntervalSince1970))\t\(Int(end.timeIntervalSince1970))\n".utf8), file = Paths.playLog
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? line.write(to: file)
        }
    }

    static func sessions() -> [(game: Int, from: Date, to: Date)] {
        sessions(in: (try? String(contentsOf: Paths.playLog, encoding: .utf8)) ?? "")
    }

    static func sessions(in text: String) -> [(game: Int, from: Date, to: Date)] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 3, let game = Int(parts[0]), let start = Double(parts[1]), let end = Double(parts[2]), end >= start else { return nil }
            return (game, Date(timeIntervalSince1970: start), Date(timeIntervalSince1970: end))
        }
    }
}
