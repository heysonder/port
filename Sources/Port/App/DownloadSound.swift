import AppKit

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

    /// The sound under way. A sound that nothing holds on to stops, and trying several shouldn't pile them up.
    @MainActor private static var playing: NSSound?

    @MainActor func play() {
        Self.playing?.stop()
        Self.playing = Bundle.main.url(forResource: "sound-\(rawValue)", withExtension: "mp3").flatMap { NSSound(contentsOf: $0, byReference: true) }
        Self.playing?.play()
    }
}
