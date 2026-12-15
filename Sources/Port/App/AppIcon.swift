import AppKit

/// The app icons to choose from in Settings. `portHole` is the one built into the app.
enum AppIcon: String, Codable, CaseIterable {
    case portHole = "wine-porthole", glass, porthole, anchor, sailboat, lighthouse, eggplant, cannon, classic

    var title: String {
        switch self {
        case .portHole: "Port Hole"
        case .glass: "Glass"
        case .porthole: "Porthole"
        case .anchor: "Anchor"
        case .sailboat: "Sailboat"
        case .lighthouse: "Lighthouse"
        case .eggplant: "Eggplant"
        case .cannon: "Cannon"
        case .classic: "Classic"
        }
    }

    /// The finished picture of the icon, as it looks in the Dock.
    var image: NSImage? {
        Bundle.main.url(forResource: "icon-\(rawValue)", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    /// The pictures fill their whole square, which suits the picker. The Dock and Finder expect
    /// the tile to sit inside a margin (824 of 1024 points), or the icon looks oversized.
    private static func withDockMargin(_ picture: NSImage) -> NSImage {
        let side: CGFloat = 1024, inset: CGFloat = 100
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            picture.draw(in: NSRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset))
            return true
        }
    }

    /// Shows this icon in the Dock now, and stamps it on the app itself so Finder, Spotlight and
    /// the Dock keep it while Port is closed. The built-in icon is restored by removing the stamp,
    /// which lets macOS draw it with its own glass again.
    @MainActor func apply() {
        let custom = self == .portHole ? nil : image.map(Self.withDockMargin)
        NSApplication.shared.applicationIconImage = custom
        let path = Bundle.main.bundlePath
        DispatchQueue.global(qos: .utility).async {
            NSWorkspace.shared.setIcon(custom, forFile: path)
        }
    }
}
