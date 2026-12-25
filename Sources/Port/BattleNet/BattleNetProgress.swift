import Foundation

/// How far signing in has got, as Battle.net's own log tells it: the launcher has no other way to say so. Only its
/// messages are looked at, and nothing of them is kept.
struct BattleNetProgress: Equatable {
    /// It has asked for the sign-in page.
    var hasBegun = false
    /// The page is there.
    var hasLoaded = false
    /// It has sent the person to their browser, to sign in with Google or another account.
    var isInBrowser = false
    /// Blizzard has accepted who they are, and it is connecting.
    var isAccepted = false
    var isSignedIn = false
    /// How long the log has been silent.
    var silence: TimeInterval = 0

    init(_ log: String = "") {
        for line in log.split(whereSeparator: \.isNewline) {
            if line.contains("UAuth: browser state changed: Login") { self = Self() }   // signed out, or starting over
            else if line.contains("UAuth: begin loading") { (hasBegun, hasLoaded) = (true, false) }
            else if line.contains("UAuth: finished loading") { hasLoaded = true }
            else if line.contains("Starting external authentication") { isInBrowser = true }
            else if line.contains("Canceling external authentication") { isInBrowser = false }
            else if line.contains("login complete, beginning connection") { isAccepted = true }
            else if line.contains("Login failed. error=") || line.contains("Logon failure. error=") { isAccepted = false }
            else if line.contains("Logged into Battle.net successfully") { isSignedIn = true }
        }
    }

    // MARK: The log

    /// It starts a new one each time it is opened. The names are dates, so the last is the newest.
    static func logs() -> [URL] {
        BattleNetProgram.users.flatMap { user in
            let folder = user.appendingPathComponent("AppData/Local/Battle.net/Logs")
            return (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        .filter { $0.lastPathComponent.hasPrefix("battle.net-") && $0.pathExtension == "log" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// - Parameter old: logs of earlier times, which say nothing about this one.
    static func now(besides old: Set<URL>) -> Self {
        let all = logs().filter { !old.contains($0) }.map { file in
            var one = Self((try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? "")
            if let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date { one.silence = -changed.timeIntervalSinceNow }
            return one
        }
        // Asked to open while it runs, it may write a second one that ends at once.
        return all.last { $0.isSignedIn } ?? all.last { $0.hasBegun } ?? all.last ?? Self()
    }
}
