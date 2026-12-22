import AppKit

/// Port's own short sounds: a finished download (`DownloadSound`), a question, a problem. The ones that were
/// considered and not used are in Resources/sound-options.
@MainActor
enum Sounds {
    /// Steam has stopped at a question and won't go on until it is answered.
    static let question = "sound-your-turn"
    /// Something went wrong: "Hm?"
    static let problem = "sound-hm"

    /// The sound under way. A sound that nothing holds on to stops, and trying several shouldn't pile them up.
    private static var playing: NSSound?

    static func play(_ name: String) {
        playing?.stop()
        playing = Bundle.main.url(forResource: name, withExtension: "mp3").flatMap { NSSound(contentsOf: $0, byReference: true) }
        playing?.play()
    }
}
