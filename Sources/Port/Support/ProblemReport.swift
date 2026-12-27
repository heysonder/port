import Foundation

/// What a player can tell about a game that didn't work. `text` is the whole of it, shown to them before it goes
/// anywhere. It leaves out names, accounts, file paths, logs, dates and anything else that says who or which Mac it is from.
/// Of a crash it says what the game's dump does about where it fell over, which is the names of programs and numbers.
struct ProblemReport {
    enum Problem: String, CaseIterable {
        case start, closed, frozen, picture, slow, sound, controls, other

        var title: String {
            switch self {
            case .start: "Didn't start"
            case .closed: "Closed by itself"
            case .frozen: "Black screen or froze"
            case .picture: "Looked wrong"
            case .slow: "Too slow"
            case .sound: "Sound"
            case .controls: "Mouse, keyboard or controller"
            case .other: "Something else"
            }
        }

        /// The title, where there is room for a word or two.
        var short: String {
            switch self {
            case .frozen: "Froze or went black"
            case .controls: "Controls"
            default: title
            }
        }

        var symbol: String {
            switch self {
            case .start: "play.slash"
            case .closed: "xmark.app"
            case .frozen: "snowflake"
            case .picture: "eye.trianglebadge.exclamationmark"
            case .slow: "tortoise"
            case .sound: "speaker.slash"
            case .controls: "gamecontroller"
            case .other: "ellipsis.bubble"
            }
        }
    }

    static let longestNote = 300

    let game: Game
    let problem: Problem
    var note = ""
    /// Said only of a game that was too slow.
    var speed: PlayReport?
    var hasMods = false
    /// What the game's crash dump says, when it left one (CrashFiles).
    var crash: [String] = []
    var setup = Setup.current

    var text: String {
        var lines = ["Game: \(game.name) (Steam \(game.id))", "Problem: \(problem.title)"]
        if problem == .slow, let speed {
            lines.append("Measured: \(Int(speed.fps.rounded())) fps, \(Int(speed.slowest.rounded())) fps at its slowest")
        }
        if hasMods { lines.append("Mods: on") }
        lines += ["Port: \(setup.port)", "Engine: \(setup.engine)", "macOS: \(setup.macOS)", "Mac: \(setup.mac)"]
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longestNote)
        if !note.isEmpty { lines.append("Note: \(note)") }
        if [.start, .closed, .frozen].contains(problem) { lines += crash }
        return lines.joined(separator: "\n")
    }

    /// What the game ran on, no more exactly than it takes to find the same kind of Mac.
    struct Setup {
        let port, engine, macOS, mac: String

        static var current: Setup {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            let engine = (try? String(contentsOf: Paths.engineVersion, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Setup(port: Updater.current, engine: engine.map { "Iridium \($0)" } ?? EngineKind.active.title,
                         macOS: "\(system.majorVersion).\(system.minorVersion)",
                         mac: "\(GraphicsCard.chip), \(ProcessInfo.processInfo.physicalMemory >> 30) GB")
        }
    }
}
