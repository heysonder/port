import Foundation

/// macOS's Game Mode, which gives a game first call on the processor and the graphics.
///
/// macOS turns it on by itself only for a Mac game in a full-screen Space, which a Windows game never is. Apple's
/// tool for developers can turn it on for the whole Mac, so Port does that while a game is open and hands it back
/// to macOS afterwards. The tool comes with Xcode; on a Mac without it, Game Mode is left alone.
enum GameMode {
    private static let tool: URL? = [
        "/Applications/Xcode.app/Contents/Developer/usr/bin/gamepolicyctl",
        "/var/db/xcode_select_link/usr/bin/gamepolicyctl",
        "/Library/Developer/CommandLineTools/usr/bin/gamepolicyctl",
    ].first(where: FileManager.default.isExecutableFile(atPath:)).map(URL.init(fileURLWithPath:))

    /// Whether Port has it turned on. Remembered, so that a Port that crashed puts it back the next time it opens.
    private static var isForced: Bool {
        get { UserDefaults.standard.bool(forKey: "gameMode.forced") }
        set { UserDefaults.standard.set(newValue, forKey: "gameMode.forced") }
    }

    /// Turns Game Mode on, or hands it back to macOS. Does nothing when it is already that way.
    @MainActor static func set(_ on: Bool) {
        guard let tool, on != isForced else { return }
        let process = Shell.process(tool, ["game-mode", "set", on ? "on" : "auto"])
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()   // a few hundredths of a second, and it has to be done before Port can quit
        if process.terminationStatus == 0 { isForced = on }
    }
}
