import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A small Mac app for each installed game, so the games appear in the Games app, Spotlight and Launchpad.
/// Opening one hands Port an address, `sh.cmf.port://play/<app id>`, and Port starts the game.
///
/// They live in a folder of their own, ~/Applications/Port Games. Only apps there that Port made are ever changed or removed.
enum GameShortcuts {
    private static let identifier = "sh.cmf.port.game."
    /// Raised when what is written below changes, so that existing shortcuts are made again.
    private static let version = 3
    private static let versionKey = "PortShortcut"

    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Port Games", isDirectory: true)
    }

    /// The game that an address asks for: `play` starts it, `game` shows its page.
    static func game(in url: URL, to action: String = "play") -> Int? {
        guard url.scheme == "sh.cmf.port", url.host == action else { return nil }
        return Int(url.lastPathComponent)
    }

    /// Tells the engine's programs which game they are. A running game takes the identity of its shortcut, so that the
    /// Games app counts it as played, and shows its own icon in the Dock.
    static func noteIDs(of games: [Game]) {
        try? games.map { "\($0.folder.lastPathComponent)\t\($0.id)\n" }.joined().write(to: Paths.gameIDs, atomically: true, encoding: .utf8)
    }

    /// Makes the folder hold exactly one app for each of `games`. Pass none to take them all away.
    static func sync(_ games: [Game]) {
        // Only the installed Port, with its real library: a copy being tried out would point the games at itself.
        guard Bundle.main.bundlePath.contains("/Applications/"), ProcessInfo.processInfo.environment["PORT_HOME"] == nil else { return }
        var wanted: [String: Game] = [:]
        for game in games {
            let name = fileName(for: game)
            wanted[wanted[name] == nil ? name : "\(name) (\(game.id))"] = game
        }
        for app in existing() where wanted[app.deletingPathExtension().lastPathComponent] == nil {
            try? FileManager.default.removeItem(at: app)
        }
        for (name, game) in wanted { make(game, at: folder.appendingPathComponent("\(name).app", isDirectory: true)) }
        if games.isEmpty { rmdir(folder.path) }   // only goes if nothing else is in it
    }

    /// Takes the folder away if nothing is left in it. Whatever someone else put there keeps it.
    static func removeFolderIfEmpty() {
        let files = FileManager.default
        if (try? files.contentsOfDirectory(atPath: folder.path)) == [".DS_Store"] {   // Finder's own note about the folder
            try? files.removeItem(at: folder.appendingPathComponent(".DS_Store"))
        }
        rmdir(folder.path)
    }

    /// The shortcuts Port made. Anything else that is in the folder is left alone.
    static func existing() -> [URL] {
        let apps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return apps.filter { ($0.pathExtension == "app") && (info(of: $0)?["CFBundleIdentifier"] as? String)?.hasPrefix(identifier) == true }
    }

    private static func info(of app: URL) -> [String: Any]? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
    }

    private static func fileName(for game: Game) -> String {
        let name = game.name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Game \(game.id)" : name
    }

    private static func make(_ game: Game, at app: URL) {
        let files = FileManager.default
        let port = Bundle.main.bundlePath
        let icon = iconFile(for: game.id)
        // What this shortcut was made from; when any of it changes, so does the shortcut.
        let stamp = "\(version) \(port) \(icon?.lastPathComponent ?? "poster")" + (IconComposer.tool == nil ? "" : " layered")
        if files.fileExists(atPath: app.path) {
            guard let old = info(of: app), (old["CFBundleIdentifier"] as? String)?.hasPrefix(identifier) == true else { return }   // not ours
            if old[versionKey] as? String == stamp, old["CFBundleIdentifier"] as? String == identifier + String(game.id) { return }
        }
        // Built beside its final place and moved in whole, so nothing ever sees half of one.
        let draft = folder.appendingPathComponent(".\(game.id).app", isDirectory: true)
        do {
            try? files.removeItem(at: draft)
            let contents = draft.appendingPathComponent("Contents")
            for part in ["MacOS", "Resources"] {
                try files.createDirectory(at: contents.appendingPathComponent(part), withIntermediateDirectories: true)
            }
            let quoted = "'" + port.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let script = """
            #!/bin/sh
            # Made by Port. Starts \(fileName(for: game)) in Port.
            exec /usr/bin/open -a \(quoted) 'sh.cmf.port://play/\(game.id)'

            """
            let program = contents.appendingPathComponent("MacOS/play")
            try script.write(to: program, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)

            var plist: [String: Any] = [
                "CFBundleIdentifier": identifier + String(game.id),
                "CFBundleName": game.name,
                "CFBundleDisplayName": game.name,
                "CFBundleExecutable": "play",
                "CFBundlePackageType": "APPL",
                "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": String(version),
                "LSApplicationCategoryType": "public.app-category.games",
                "LSMinimumSystemVersion": "14.0",
                // It starts with a script, which macOS would otherwise offer to install Rosetta for.
                "LSArchitecturePriority": ["arm64", "x86_64"],
                "LSRequiresNativeExecution": true,
                versionKey: stamp,
            ]
            if let art = art(for: game.id, from: icon) {
                plist.merge(addIcon(art, to: contents.appendingPathComponent("Resources"))) { $1 }
            }
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            if files.fileExists(atPath: app.path) { try files.removeItem(at: app) }
            try files.moveItem(at: draft, to: app)
            LSRegisterURL(app as CFURL, true)
        } catch {
            try? files.removeItem(at: draft)
        }
    }

    // MARK: Icons

    /// The game's Windows icon. Steam downloads it when it installs a game, and notes which one it is in the registry.
    ///
    /// Steam does that only when it installs the game, so on Iridium 27 the games brought over from Iridium 26 have no
    /// icon in its Steam. Their icon then comes from Iridium 26's Steam, which is only read, and Port keeps a copy of it
    /// under the same name, so the icon is still there once Iridium 26 has been removed, and looks the same on both.
    static func iconFile(for id: Int) -> URL? {
        guard StoreKind(of: id) == .steam else { return nil }   // `art` looks inside the game itself
        if let file = iconFile(for: id, in: Paths.cellar) { return file }
        guard EngineKind.active != .iridium26 else { return nil }
        let kept = Paths.icons.appendingPathComponent("Windows/\(id)")
        if let file = iconFile(for: id, in: Paths.cellar(for: .iridium26)) {
            let copy = kept.appendingPathComponent(file.lastPathComponent)
            if !FileManager.default.fileExists(atPath: copy.path) {
                try? FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: file, to: copy)
            }
            return file
        }
        return (try? FileManager.default.contentsOfDirectory(at: kept, includingPropertiesForKeys: nil))?.first { $0.pathExtension == "ico" }
    }

    private static func iconFile(for id: Int, in cellar: URL) -> URL? {
        guard let registry = try? String(contentsOf: cellar.appendingPathComponent("system.reg"), encoding: .utf8),
              let section = registry.range(of: "Uninstall\\\\Steam App \(id)]") else { return nil }
        let rest = registry[section.upperBound...]
        let values = rest[..<(rest.range(of: "\n[")?.lowerBound ?? rest.endIndex)]
        guard let line = values.split(separator: "\n").first(where: { $0.hasPrefix("\"DisplayIcon\"=") }),
              let name = line.components(separatedBy: "\\\\").last?.trimmingCharacters(in: CharacterSet(charactersIn: "\"\r")),
              name.hasSuffix(".ico") else { return nil }
        let file = cellar.appendingPathComponent("drive_c/Program Files (x86)/Steam/steam/games/\(name)")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// The largest picture in an icon file.
    static func picture(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }.max { $0.width < $1.width }
    }

    /// The game's icon as a Mac-style tile, for showing inside Port.
    static func icon(for id: Int, side: Int) -> CGImage? {
        if let made = try? Data(contentsOf: IconStore.file("\(id)")), let image = PictureStore.decode(made, side: side) { return image }
        guard let art = art(for: id, from: iconFile(for: id)) else { return nil }
        return GameIcon.tile(art, side: side)
    }

    static func art(for id: Int, from file: URL?) -> CGImage? {
        if let program = Stores.shelf(for: id)?.program(of: id), let inside = IconStore.picture(inside: program) { return inside }
        let icon = file.flatMap(picture)
        if (icon?.width ?? 0) < 64, let poster = Artwork.cached(for: id).flatMap(picture) { return poster }
        return icon
    }

    /// Puts the game's icon into an app, and gives what the app's Info.plist has to say about it.
    /// `badge`, when given, goes into the corner as a layer of its own: on a Mac with Icon Composer it is part of the
    /// real layered icon, lit and shadowed with the rest; otherwise the caller draws it on top.
    static func addIcon(_ art: CGImage, to resources: URL, badge: CGImage? = nil) -> [String: Any] {
        let file = resources.appendingPathComponent("Game.icns")
        guard let icns = CGImageDestinationCreateWithURL(file as CFURL, UTType.icns.identifier as CFString, 5, nil) else { return [:] }
        for side in [1024, 512, 256, 128, 32] {
            guard let image = GameIcon.tile(art, side: side) else { return [:] }
            CGImageDestinationAddImage(icns, image, nil)
        }
        guard CGImageDestinationFinalize(icns) else { return [:] }
        guard let composer = IconComposer.tool, IconComposer.compile(art, with: composer, into: resources, badge: badge) else { return ["CFBundleIconFile": "Game"] }
        return ["CFBundleIconFile": "Game", "CFBundleIconName": IconComposer.name]
    }
}
