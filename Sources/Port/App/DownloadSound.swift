import Foundation

/// What Port plays when a game has finished downloading.
enum DownloadSound: String, Codable, CaseIterable {
    case none
    case still
    case deepWater = "deep-water"
    case allDone = "all-done"
    case calmChord = "calm-chord"

    var title: String {
        switch self {
        case .none: "None"
        case .still: "Still"
        case .deepWater: "Deep Water"
        case .allDone: "All Done"
        case .calmChord: "Calm Chord"
        }
    }

    @MainActor func play() { if self != .none { Sounds.play("sound-\(rawValue)") } }
}
