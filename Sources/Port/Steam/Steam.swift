import Foundation

/// Talking to the Windows Steam client.
enum Steam {
    static let installerURL = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!

    /// True once someone has signed in. Until then Steam has to be allowed to show its sign-in window.
    static var hasSignedIn: Bool { FileManager.default.fileExists(atPath: Paths.steamLogin.path) }

    /// Starts Steam, or hands the arguments to the Steam that is already running.
    /// - Parameter newSession: true when this call starts Steam, which also starts a new log.
    static func run(_ arguments: [String], frameRateCounter: Bool, newSession: Bool) throws {
        let steam = Shell.process(Paths.wine, ["steam.exe"] + arguments,
                                  environment: Engine.environment(frameRateCounter: frameRateCounter),
                                  directory: Paths.steam, log: "steam.log", freshLog: newSession)
        try steam.run()
    }

    /// Accepts "4121170" or any store link containing /app/4121170.
    static func appID(from input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Int(text) { return id }
        guard let match = text.range(of: #"app/(\d+)"#, options: .regularExpression) else { return nil }
        return Int(text[match].dropFirst(4))
    }
}
