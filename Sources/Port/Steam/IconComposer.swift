import Foundation
import ImageIO
import UniformTypeIdentifiers

/// On a Mac with Xcode, game icons are made as true layered icons, the kind Icon Composer makes: macOS then draws the
/// glass, and follows the icon style in System Settings. Everyone else gets the picture that `GameIcon` draws.
enum IconComposer {
    static let name = "Game"

    /// Xcode's icon compiler, found without running anything: without Xcode, asking for a tool by name makes macOS offer to install it.
    static var tool: URL? {
        let chosen = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")).map { URL(fileURLWithPath: $0) }
        return [chosen, URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer")].compactMap { $0 }.first { developer in
            // Layered icons came with Xcode 26, and so did this app inside it.
            FileManager.default.fileExists(atPath: developer.deletingLastPathComponent().appendingPathComponent("Applications/Icon Composer.app").path)
                && FileManager.default.isExecutableFile(atPath: developer.appendingPathComponent("usr/bin/actool").path)
        }?.appendingPathComponent("usr/bin/actool")
    }

    /// Writes Assets.car into `resources`. False if it didn't work out, which leaves the plain icon to be used.
    static func compile(_ art: CGImage, with tool: URL, into resources: URL, badge: CGImage? = nil) -> Bool {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("port-icon-\(UUID().uuidString)")
        defer { try? files.removeItem(at: work) }
        do {
            guard var (layers, background) = GameIcon.parts(art), !layers.isEmpty else { return false }
            let artLayers = layers.count
            if let badge, let corner = cornered(badge) { layers.append(corner) }
            let document = work.appendingPathComponent("\(name).icon"), out = work.appendingPathComponent("out")
            try files.createDirectory(at: document.appendingPathComponent("Assets"), withIntermediateDirectories: true)
            try files.createDirectory(at: out, withIntermediateDirectories: true)
            for (n, layer) in layers.enumerated() {
                guard let file = CGImageDestinationCreateWithURL(document.appendingPathComponent("Assets/\(n).png") as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
                CGImageDestinationAddImage(file, layer, nil)
                guard CGImageDestinationFinalize(file) else { return false }
            }
            try JSONSerialization.data(withJSONObject: describe(artLayers, background, badged: layers.count > artLayers)).write(to: document.appendingPathComponent("icon.json"))
            _ = Shell.output(tool.path, [document.path, "--compile", out.path, "--app-icon", name, "--platform", "macosx",
                                         "--minimum-deployment-target", "14.0", "--output-partial-info-plist", work.appendingPathComponent("info.plist").path])
            try files.copyItem(at: out.appendingPathComponent("Assets.car"), to: resources.appendingPathComponent("Assets.car"))
            return true
        } catch {
            return false
        }
    }

    /// The badge on a canvas the size of the icon, in the lower right corner.
    private static func cornered(_ badge: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(badge, in: CGRect(x: 540, y: 60, width: 440, height: 440))
        return context.makeImage()
    }

    private static func describe(_ count: Int, _ background: GameIcon.Tone?, badged: Bool = false) -> [String: Any] {
        func fill(_ tone: GameIcon.Tone) -> [String: Any] {
            let text = { (tone: GameIcon.Tone) in String(format: "srgb:%.5f,%.5f,%.5f,1.00000", tone.r, tone.g, tone.b) }
            return ["linear-gradient": [text(tone.lighter(0.10)), text(tone.darker(0.16))]]
        }
        // Without a color of its own it gets the background Port's icon has, which macOS adapts to the icon style.
        var document: [String: Any] = ["fill": ["automatic-gradient": "extended-srgb:0.11000,0.11000,0.12500,1.00000"]]
        if let background {
            // Said for dark too: left to itself, macOS makes the background of a dark icon black, whatever is on it.
            document = ["fill-specializations": [["value": fill(background)], ["appearance": "dark", "value": fill(background)]]]
        }
        return document.merging([
            // Icon Composer lists groups front first; the badge, if any, is the last layer written and goes in front.
            "groups": (badged ? [["layers": [["glass": false, "image-name": "\(count).png", "name": "badge"]],
                                  "shadow": ["kind": "neutral", "opacity": 0.8], "specular": false,
                                  "translucency": ["enabled": false, "value": 0.5]] as [String: Any]] : [])
                + (0..<count).map { n in
                ["layers": [["glass": true, "image-name": "\(n).png", "name": "\(n)"]],
                 "shadow": ["kind": "neutral", "opacity": 0.7], "specular": true, "translucency": ["enabled": false, "value": 0.5]] as [String: Any]
            },
            "supported-platforms": ["squares": ["macOS"]],
        ]) { $1 }
    }
}
