import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The finished picture of each game's icon, and of Port's Steam, exactly as macOS draws it in the icon style chosen in
/// System Settings. Port's own lists show it, and so does the Dock while the game runs: macOS restyles the icons of
/// apps, but a running Windows program hands the Dock a picture, which is shown as it comes (engine/companion/icon.m).
enum IconStore {
    static let steam = "steam"
    private static let version = 2

    static func file(_ name: String) -> URL { Paths.icons.appendingPathComponent("\(name).png") }

    /// The choices in System Settings that change how an icon looks.
    static var style: String {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]
        return ["AppleIconAppearanceTheme", "AppleInterfaceStyle", "AppleIconAppearanceTintColor", "AppleAccentColor"].map { global[$0].map { "\($0)" } ?? "-" }.joined(separator: " ")
    }

    /// Makes the pictures that are missing or out of date. True if any changed.
    static func refresh(_ games: [Int], portIcon: String) -> Bool {
        try? FileManager.default.createDirectory(at: Paths.icons, withIntermediateDirectories: true)
        let tool = IconComposer.tool == nil ? "drawn" : "layered", style = style
        var changed = false
        for id in games {
            let icon = GameShortcuts.iconFile(for: id)
            changed = update("\(id)", "\(version) \(tool) \(style) \(icon?.lastPathComponent ?? "poster")") { GameShortcuts.art(for: id, from: icon).flatMap(rendered) } || changed
        }
        let program = Paths.steam.appendingPathComponent("steam.exe")
        let size = (try? FileManager.default.attributesOfItem(atPath: program.path)[.size] as? Int) ?? 0
        return update(steam, "\(version) \(tool) \(style) \(size) \(portIcon)") { picture(inside: program).flatMap(rendered).flatMap(badged) } || changed
    }

    private static func update(_ name: String, _ stamp: String, _ make: () -> CGImage?) -> Bool {
        let note = Paths.icons.appendingPathComponent("\(name).txt")
        if (try? String(contentsOf: note, encoding: .utf8)) == stamp, FileManager.default.fileExists(atPath: file(name).path) { return false }
        let data = NSMutableData()
        guard let image = make(), let out = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out), (try? data.write(to: file(name), options: .atomic)) != nil else { return false }
        try? stamp.write(to: note, atomically: true, encoding: .utf8)
        return true
    }

    /// An app that exists only long enough for macOS to draw its icon.
    private static func rendered(_ art: CGImage) -> CGImage? {
        let files = FileManager.default, app = files.temporaryDirectory.appendingPathComponent("port-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: app) }
        let contents = app.appendingPathComponent("Contents")
        do {
            for part in ["MacOS", "Resources"] { try files.createDirectory(at: contents.appendingPathComponent(part), withIntermediateDirectories: true) }
            let program = contents.appendingPathComponent("MacOS/icon")
            try "#!/bin/sh\n".write(to: program, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            var plist = GameShortcuts.addIcon(art, to: contents.appendingPathComponent("Resources"))
            guard !plist.isEmpty else { return nil }
            plist.merge(["CFBundleIdentifier": "sh.cmf.port.icon", "CFBundleExecutable": "icon", "CFBundlePackageType": "APPL"]) { $1 }
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        } catch { return nil }
        return pixels(NSWorkspace.shared.icon(forFile: app.path))
    }

    private static func pixels(_ icon: NSImage) -> CGImage? {
        var space = NSRect(x: 0, y: 0, width: 512, height: 512)
        return icon.cgImage(forProposedRect: &space, context: nil, hints: [.ctm: AffineTransform(scale: 2)])
    }

    /// With Port's icon in the corner, which tells its Steam from Steam for Mac.
    private static func badged(_ icon: CGImage) -> CGImage? {
        guard let port = pixels(NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)),
              let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(icon, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        context.draw(port, in: CGRect(x: 512, y: 0, width: 512, height: 512))
        return context.makeImage()
    }

    /// The largest icon inside a Windows program. The large ones are kept as ordinary PNG files.
    private static func picture(inside program: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: program, options: .mappedIfSafe) else { return nil }
        let start = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), end = Data("IEND".utf8)
        var best: CGImage?, from = data.startIndex
        while let head = data.range(of: start, in: from..<data.endIndex), let tail = data.range(of: end, in: head.upperBound..<data.endIndex) {
            from = tail.upperBound
            guard let source = CGImageSourceCreateWithData(data.subdata(in: head.lowerBound..<min(data.endIndex, tail.upperBound + 4)) as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == image.height, image.width > best?.width ?? 63 else { continue }
            best = image
        }
        return best
    }
}
