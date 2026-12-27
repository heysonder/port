import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The finished picture of each game's icon, and of Port's Steam, exactly as macOS draws it in the icon style chosen in
/// System Settings. Port's own lists show it, and so does the Dock while the game runs: macOS restyles the icons of
/// apps, but a running Windows program hands the Dock a picture, which is shown as it comes (engine/companion/icon.m).
enum IconStore {
    static let steam = "steam"
    private static let version = 3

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
            changed = update("\(id)", "\(version) \(tool) \(style) \(icon?.lastPathComponent ?? "poster")") { GameShortcuts.art(for: id, from: icon).flatMap { rendered($0) } } || changed
        }
        let program = Paths.steam.appendingPathComponent("steam.exe")
        let size = (try? FileManager.default.attributesOfItem(atPath: program.path)[.size] as? Int) ?? 0
        return update(steam, "\(version) \(tool) \(style) \(size) \(portIcon) corner") {
            guard let art = picture(inside: program).flatMap(steamArt) else { return nil }
            // Port's badge sits over the corner, half off the icon, as the engine puts it on every other program's.
            return rendered(art).flatMap { badged($0) }
        } || changed
    }

    /// Programs installed outside Steam, such as a game's own launcher, get an icon made the same way as a game's, from
    /// the largest picture inside the program, and their own name ("Rockstar Games Launcher", not "Launcher"). The engine
    /// would show them in the Dock with their small Windows icon, under the loader's name. The pictures are
    /// program-<key>.png, and the names programs.txt, a line for each program: key, tab, name. The key comes from the
    /// program's Windows path (`programKey`), which is how engine/companion/icon.m finds the program again.
    static func refreshPrograms() -> Bool {
        let files = FileManager.default, drive = Paths.cellar.appendingPathComponent("drive_c")
        try? files.createDirectory(at: Paths.icons, withIntermediateDirectories: true)
        let tool = IconComposer.tool == nil ? "drawn" : "layered", style = style
        var names = steamNames, changed = false
        for top in ["Program Files", "Program Files (x86)"] {
            let root = drive.appendingPathComponent(top)
            guard let walker = files.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { continue }
            for case let file as URL in walker {
                let name = file.lastPathComponent.lowercased(), values = try? file.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true {
                    if walker.level >= 4 || skippedFolder(name) { walker.skipDescendants() }
                    continue
                }
                guard name.hasSuffix(".exe"), !skippedProgram(name) else { continue }
                let windows = "c:\\" + ([top] + file.path.dropFirst(root.path.count + 1).split(separator: "/").map(String.init)).joined(separator: "\\")
                let key = programKey(windows), size = values?.fileSize ?? 0
                if let own = ownName(of: file) { names.append("\(key)\t\(own)") }
                changed = updateProgram("program-\(key)", "\(version) \(tool) \(style) \(size)") { picture(inside: file).flatMap { rendered($0) } } || changed
            }
        }
        let text = names.sorted().joined(separator: "\n") + "\n"
        if (try? String(contentsOf: programList, encoding: .utf8)) != text { try? text.write(to: programList, atomically: true, encoding: .utf8) }
        return changed
    }

    private static var programList: URL { Paths.icons.appendingPathComponent("programs.txt") }

    /// The lines for Steam's browser helper, which owns every window Steam shows. Iridium 27 runs a program from a copy
    /// of its loader named as the list says, and the Dock calls it by that; without a line it says "wine". The name is
    /// the one the engine gives it everywhere else, which tells it from Steam for Mac. Which of the two folders Steam
    /// runs it from depends on the Windows version it sees, and neither is there before Steam's first update.
    private static var steamNames: [String] {
        ["cef.win64", "cef.win7x64"].map { "\(programKey("c:\\Program Files (x86)\\Steam\\bin\\cef\\\($0)\\steamwebhelper.exe"))\tSteam (Port)" }
    }

    /// Puts Steam's lines in the list at once, for a Steam about to start: `refreshPrograms` looks through every
    /// program first and can finish after Steam is up.
    static func nameSteam() {
        let lines = ((try? String(contentsOf: programList, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        let missing = steamNames.filter { !lines.contains($0) }
        guard !missing.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Paths.icons, withIntermediateDirectories: true)
        try? ((lines + missing).sorted().joined(separator: "\n") + "\n").write(to: programList, atomically: true, encoding: .utf8)
    }

    /// FNV-1a, 64 bits, of the Windows path in lower case, in hex: engine/companion/icon.m works it out the same way.
    static func programKey(_ windowsPath: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in windowsPath.lowercased().utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(format: "%016llx", hash)
    }

    private static func skippedFolder(_ name: String) -> Bool {
        ["steam", "common files", "internet explorer", "windows nt", "windows media player", "windows defender", "windowsapps",
         "windows photo viewer", "windows mail", "windows journal", "windows sidebar", "microsoft.net", "msbuild", "reference assemblies",
         "redistributables", "redist", "_commonredist", "directx", "thirdparty"].contains(name)
    }

    private static func skippedProgram(_ name: String) -> Bool {
        ["uninst", "setup", "redist", "patcher", "crash", "errorhandler", "installer", "update", "service"].contains { name.contains($0) }
    }

    /// The name a program gives itself in its version information: what Windows shows as its description.
    private static func ownName(of program: URL) -> String? {
        guard let data = try? Data(contentsOf: program, options: .mappedIfSafe) else { return nil }
        for field in ["FileDescription", "ProductName"] {
            guard let at = data.range(of: field.data(using: .utf16LittleEndian)!) else { continue }
            var start = at.upperBound
            while start + 1 < data.endIndex, data[start] == 0, data[start + 1] == 0 { start += 2 }
            var end = start
            while end + 1 < data.endIndex, !(data[end] == 0 && data[end + 1] == 0), end - start < 256 { end += 2 }
            if let text = String(data: data[start..<end], encoding: .utf16LittleEndian)?.trimmingCharacters(in: .whitespacesAndNewlines),
               text.count > 1, !text.contains("\t"), !text.contains("\n") { return text }
        }
        return nil
    }

    /// As `update`, but a program with no picture to make one from is noted too, so it isn't looked through again.
    private static func updateProgram(_ name: String, _ stamp: String, _ make: () -> CGImage?) -> Bool {
        let note = Paths.icons.appendingPathComponent("\(name).txt")
        if let old = try? String(contentsOf: note, encoding: .utf8), old == stamp || old == stamp + " none" { return false }
        if update(name, stamp, make) { return true }
        try? FileManager.default.removeItem(at: file(name))
        try? (stamp + " none").write(to: note, atomically: true, encoding: .utf8)
        return false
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
    private static func rendered(_ art: CGImage, badge: CGImage? = nil) -> CGImage? {
        let files = FileManager.default, app = files.temporaryDirectory.appendingPathComponent("port-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: app) }
        let contents = app.appendingPathComponent("Contents")
        do {
            for part in ["MacOS", "Resources"] { try files.createDirectory(at: contents.appendingPathComponent(part), withIntermediateDirectories: true) }
            let program = contents.appendingPathComponent("MacOS/icon")
            try "#!/bin/sh\n".write(to: program, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            var plist = GameShortcuts.addIcon(art, to: contents.appendingPathComponent("Resources"), badge: badge)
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

    /// Steam's Windows icon is a blue disc inside a thin white rim, which the white arm of the logo runs into on
    /// the left. Split into layers as it is, the rim goes and the disc looks cut off on that side. So it is redrawn
    /// first: a whole disc in Steam's blues, and only the white logo on it, centred, without the rim.
    private static func steamArt(_ art: CGImage) -> CGImage? {
        let side = 512, space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let source = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: info),
              let out = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: info) else { return nil }
        source.interpolationQuality = .high
        source.draw(art, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = source.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        func pixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {   // y from the top
            let i = (y * side + x) * 4
            return (data[i], data[i + 1], data[i + 2], data[i + 3])
        }
        // The disc: from the first and last rows that have anything in them.
        var top = side, bottom = 0
        for y in 0..<side { for x in stride(from: 0, to: side, by: 4) where pixel(x, y).a > 128 { top = min(top, y); bottom = max(bottom, y) } }
        guard bottom > top else { return nil }
        let radius = Double(bottom - top) / 2, centre = (x: Double(side) / 2, y: Double(top + bottom) / 2)
        func blue(at y: Int) -> CGColor {   // the disc's own colour down its middle, skipping the white logo
            for dx in [0, -radius * 0.5, radius * 0.5] {
                let p = pixel(Int(centre.x + dx), y)
                if p.a > 200, !(p.r > 200 && p.g > 200 && p.b > 200) {
                    return CGColor(srgbRed: CGFloat(p.r) / 255, green: CGFloat(p.g) / 255, blue: CGFloat(p.b) / 255, alpha: 1)
                }
            }
            return CGColor(srgbRed: 0.1, green: 0.2, blue: 0.4, alpha: 1)
        }
        let inner = radius * 0.94, high = Int(centre.y - inner * 0.85), low = Int(centre.y + inner * 0.85)
        let disc = CGRect(x: centre.x - inner, y: Double(side) - centre.y - inner, width: inner * 2, height: inner * 2)
        out.saveGState()
        out.addEllipse(in: disc); out.clip()
        if let gradient = CGGradient(colorsSpace: space, colors: [blue(at: high), blue(at: low)] as CFArray, locations: nil) {
            out.drawLinearGradient(gradient, start: CGPoint(x: 0, y: disc.maxY), end: CGPoint(x: 0, y: disc.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        out.restoreGState()
        // The logo: the white inside the rim.
        guard let target = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0..<side {
            for x in 0..<side {
                let p = pixel(x, y), dx = Double(x) - centre.x, dy = Double(y) - centre.y
                let whiteness = Double(min(p.r, p.g, p.b)) * Double(p.a) / 255
                guard whiteness > 110, (dx * dx + dy * dy).squareRoot() < inner * 0.985 else { continue }
                let cover = min(1, (whiteness - 110) / 110), j = (y * side + x) * 4   // memory rows run from the top, as `pixel` reads them
                for k in 0..<3 { target[j + k] = UInt8(Double(target[j + k]) * (1 - cover) + 255 * cover) }
                target[j + 3] = 255
            }
        }
        return out.makeImage()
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
