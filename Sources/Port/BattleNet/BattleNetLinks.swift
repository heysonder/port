import AppKit

/// Which of the Mac's browsers opens Battle.net's sign-in with Google or another account.
///
/// Blizzard's last page there hands the result to Battle.net at http://127.0.0.1. Safari doesn't let a secure page do
/// that (WebKit bug 171934), so with Safari it never finishes, which is the same for Blizzard's own app for the Mac.
/// Browsers built on Firefox or Chrome allow it, though newer ones ask the person first.
///
/// Wine opens a link with the first program of a list that it finds, and `xdg-open`, which a Mac doesn't have, is the
/// first. So Battle.net gets one on its PATH, and only Battle.net and what it starts. It sends Blizzard's sign-in to
/// the chosen browser and every other link to the default one. The Mac's own settings aren't touched.
@MainActor
enum BattleNetLinks {
    /// Known to let that page reach Battle.net, by their engine.
    private static let suitable = [
        "com.google.chrome", "org.mozilla.firefox", "app.zen-browser.zen", "com.brave.browser", "com.microsoft.edgemac",
        "company.thebrowser.browser", "com.operasoftware.opera", "com.vivaldi.vivaldi", "org.chromium.chromium",
    ]

    private static func identity(_ app: URL?) -> String? { app.flatMap(Bundle.init(url:))?.bundleIdentifier?.lowercased() }

    enum Choice: Equatable {
        /// The default browser will do.
        case usual
        /// This one instead.
        case other(id: String, name: String)
        /// There is only Safari, or one like it.
        case none
    }

    static var choice: Choice {
        let workspace = NSWorkspace.shared
        if let page = URL(string: "https://account.battle.net"), let id = identity(workspace.urlForApplication(toOpen: page)), suitable.contains(id) { return .usual }
        for id in suitable {
            guard let app = workspace.urlForApplication(withBundleIdentifier: id) else { continue }
            return .other(id: Bundle(url: app)?.bundleIdentifier ?? id, name: FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: ""))
        }
        return .none
    }

    private static var folder: URL { Paths.home.appendingPathComponent("Settings/Links", isDirectory: true) }

    static func script(for id: String) -> String {
        """
        #!/bin/sh
        # Made by Port. Battle.net's sign-in can't finish in Safari, so it opens in another browser; other links don't.
        page=${1#https://}
        host=${page%%/*}
        case "$1|$host|${page#*/}" in
        https://*"|"*.battle.net"|"login/*) /usr/bin/open -b '\(id)' "$1" || exec /usr/bin/open "$1";;
        *) exec /usr/bin/open "$1";;
        esac

        """
    }

    /// What Battle.net needs in its environment for that. Nothing when the default browser will do, or there is no other.
    static func environment() -> [String: String] {
        guard case .other(let id, _) = choice, !id.contains("'") else { return [:] }
        let file = folder.appendingPathComponent("xdg-open")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try script(for: id).write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        } catch { return [:] }   // then the default browser gets it
        return ["PATH": folder.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")]
    }

    static func remove() { try? FileManager.default.removeItem(at: folder) }
}
