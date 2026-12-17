import SwiftUI

/// `Port --snapshot out.png [--demo] [--game <app id> [--more]]` renders the window's content to an image, for checking the interface
/// without clicking through it. The toolbar belongs to the real window and is not part of the picture.
@MainActor
enum Snapshot {
    private static let demo: [Game] = [
        game(4121170, "Fears to Fathom - Scratch Creek", 13_400_000_000),
        game(730, "Counter-Strike 2", 61_000_000_000),
        game(1332010, "Stray", 7_600_000_000),
        game(391540, "Undertale", 160_000_000),
        game(255710, "Cities: Skylines", 14_000_000_000, flags: 1026, downloaded: 5_900_000_000),
    ]

    private static func game(_ id: Int, _ name: String, _ size: Int64, flags: Int = 4, downloaded: Int64 = 0) -> Game {
        Game(id: id, name: name, folder: Paths.steam, sizeOnDisk: size, stateFlags: flags,
             bytesToDownload: flags == 4 ? 0 : size, bytesDownloaded: downloaded)
    }

    static func render(to path: String, demo useDemo: Bool, install: Bool = false, preview: Int? = nil, game: Int? = nil, more: Bool = false) {
        _ = NSApplication.shared
        let size = NSSize(width: 1040, height: more ? 1500 : 680)
        let model = AppModel(demo: useDemo ? demo : nil)
        model.viewing = game
        model.showsMoreInfo = more
        if let preview {   // the page of a game that isn't installed
            Task { @MainActor in
                await model.loadDiscover()
                model.previewing = await Store.games([preview], filtered: false).first
            }
        }
        let base = install || preview != nil ? AnyView(DiscoverView()) : AnyView(RootView())
        let root = base.environment(model).frame(width: size.width, height: size.height).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(more ? 9 : useDemo || game != nil ? 4 : 1))   // long enough for poster art to arrive
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// `Port --setup` runs first-run setup with no window and reports the outcome. Together with `PORT_HOME` it
/// rehearses a clean install: `PORT_HOME=/tmp/port-test Port.app/Contents/MacOS/Port --setup`.
@MainActor
enum SetupRehearsal {
    static func run() -> Int32 {
        _ = NSApplication.shared
        let setup = SetupModel()
        var finished = false
        Task {
            await setup.run()
            finished = true
        }
        var lastStep: SetupModel.Step?
        while !finished {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            if setup.current != lastStep, let step = setup.current {
                print("\(step.title)…")
                lastStep = step
            }
        }
        if let failure = setup.failure { print("Setup failed: \(failure)"); return 1 }
        print(setup.isComplete ? "Setup complete in \(Paths.home.path)" : "Setup stopped before finishing")
        return setup.isComplete ? 0 : 1
    }
}
