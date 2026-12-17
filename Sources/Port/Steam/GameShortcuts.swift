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
    private static let version = 1
    private static let versionKey = "PortShortcut"

    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Port Games", isDirectory: true)
    }

    /// The game that an address asks for: `play` starts it, `game` shows its page.
    static func game(in url: URL, to action: String = "play") -> Int? {
        guard url.scheme == "sh.cmf.port", url.host == action else { return nil }
        return Int(url.lastPathComponent)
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
        // A running game takes the identity of its shortcut, so that the Games app counts it as played.
        try? games.map { "\($0.folder.lastPathComponent)\t\($0.id)\n" }.joined().write(to: Paths.gameIDs, atomically: true, encoding: .utf8)
        for app in existing() where wanted[app.deletingPathExtension().lastPathComponent] == nil {
            try? FileManager.default.removeItem(at: app)
        }
        for (name, game) in wanted { make(game, at: folder.appendingPathComponent("\(name).app", isDirectory: true)) }
        if games.isEmpty { rmdir(folder.path) }   // only goes if nothing else is in it
    }

    /// The shortcuts Port made. Anything else that is in the folder is left alone.
    private static func existing() -> [URL] {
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
        let stamp = "\(version) \(port) \(icon?.lastPathComponent ?? "poster")"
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
            if writeIcon(for: game.id, from: icon, to: contents.appendingPathComponent("Resources/Game.icns")) {
                plist["CFBundleIconFile"] = "Game"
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
    static func iconFile(for id: Int) -> URL? {
        guard let registry = try? String(contentsOf: Paths.cellar.appendingPathComponent("system.reg"), encoding: .utf8),
              let section = registry.range(of: "Uninstall\\\\Steam App \(id)]") else { return nil }
        let rest = registry[section.upperBound...]
        let values = rest[..<(rest.range(of: "\n[")?.lowerBound ?? rest.endIndex)]
        guard let line = values.split(separator: "\n").first(where: { $0.hasPrefix("\"DisplayIcon\"=") }),
              let name = line.components(separatedBy: "\\\\").last?.trimmingCharacters(in: CharacterSet(charactersIn: "\"\r")),
              name.hasSuffix(".ico") else { return nil }
        let file = Paths.steam.appendingPathComponent("steam/games/\(name)")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// The largest picture in an icon file.
    static func picture(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }.max { $0.width < $1.width }
    }

    /// The game's icon as a Mac-style tile, for showing inside Port.
    static func icon(for id: Int, side: Int) -> CGImage? {
        guard let art = art(for: id, from: iconFile(for: id)) else { return nil }
        return tile(art, fills: fillsTile(art), side: side)
    }

    private static func art(for id: Int, from file: URL?) -> CGImage? {
        let icon = file.flatMap(picture)
        if (icon?.width ?? 0) < 64, let poster = Artwork.cached(for: id).flatMap(picture) { return poster }
        return icon
    }

    private static func fillsTile(_ art: CGImage) -> Bool { isOpaqueSquare(art) || art.width != art.height }

    /// Draws the game's icon the way Mac icons look: a rounded tile inside a margin. A picture that fills its square
    /// becomes the tile; one with a shape of its own sits on a dark one. Without a usable icon, the poster is cropped.
    private static func writeIcon(for id: Int, from file: URL?, to url: URL) -> Bool {
        guard let art = art(for: id, from: file), let icns = CGImageDestinationCreateWithURL(url as CFURL, UTType.icns.identifier as CFString, 5, nil) else { return false }
        let fills = fillsTile(art)
        for side in [1024, 512, 256, 128, 32] {
            guard let image = tile(art, fills: fills, side: side) else { return false }
            CGImageDestinationAddImage(icns, image, nil)
        }
        return CGImageDestinationFinalize(icns)
    }

    private static func tile(_ art: CGImage, fills: Bool, side: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let unit = CGFloat(side) / 1024
        let plate = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
        context.addPath(CGPath(roundedRect: plate, cornerWidth: 185 * unit, cornerHeight: 185 * unit, transform: nil))
        context.clip()
        let colors = [CGColor(srgbRed: 0.20, green: 0.20, blue: 0.23, alpha: 1), CGColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1)]
        if let shade = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) {
            context.drawLinearGradient(shade, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
        }
        let room = fills ? plate : plate.insetBy(dx: 92 * unit, dy: 92 * unit)
        let width = CGFloat(art.width), height = CGFloat(art.height)
        let scale = fills ? max(room.width / width, room.height / height) : min(room.width / width, room.height / height)
        context.draw(art, in: CGRect(x: room.midX - width * scale / 2, y: room.midY - height * scale / 2, width: width * scale, height: height * scale))
        return context.makeImage()
    }

    /// Whether the picture reaches into its corners, judged on a small copy of it.
    private static func isOpaqueSquare(_ art: CGImage) -> Bool {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(art, in: CGRect(x: 0, y: 0, width: side, height: side))
        let near = 1, far = side - 2
        return [(near, near), (near, far), (far, near), (far, far)].allSatisfy { pixels[($0.1 * side + $0.0) * 4 + 3] > 200 }
    }
}
