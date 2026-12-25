import SwiftUI

/// `Port --snapshot out.png [--demo] [--game <app id> [--more]] [--settings <pane>] [--post <app id>]` renders the window's content to an image, for checking the interface
/// without clicking through it. `PORT_SNAPSHOT_WIDTH` and `PORT_SNAPSHOT_HEIGHT` change its size. The toolbar belongs to the real window and is not part of the picture.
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

    static func render(to path: String, demo useDemo: Bool, install: Bool = false, preview: Int? = nil, game: Int? = nil, more: Bool = false, settings: SettingsView.Pane? = nil, post: String? = nil) {
        _ = NSApplication.shared
        let size = settings != nil ? NSSize(width: SettingsView.width, height: 620) : NSSize(width: ProcessInfo.processInfo.environment["PORT_SNAPSHOT_WIDTH"].flatMap(Double.init) ?? 1040, height: ProcessInfo.processInfo.environment["PORT_SNAPSHOT_HEIGHT"].flatMap(Double.init) ?? (more ? 1500 : 680))
        let uninstalls = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_UNINSTALL"] != nil   // its wall shows the real games' icons
        let library = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_LIBRARY"] != nil   // the real games, as they are, with their icons
        let model = AppModel(demo: ProcessInfo.processInfo.environment["PORT_SNAPSHOT_EMPTY"] != nil ? [] : useDemo ? demo : uninstalls || library ? Library.scan() : nil)
        if library {
            _ = IconStore.refresh(model.games.map(\.id), portIcon: "wine-porthole")
        }
        model.viewing = game
        model.showsMoreInfo = more
        if let version = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_ENGINE_UPDATE"] { model.previewEngineUpdate(version) }   // with --demo
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_SETUP"] != nil { model.setup.start() }
        SetupView.previewsChoices = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_CHOICES"] != nil
        SetupView.previewsEngines = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_ENGINES"] != nil
        // With PORT_SNAPSHOT_CONSIDERING: the story of the move to Iridium 27, at this page (0, 1, 2).
        if let page = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_IRIDIUM_PAGE"].flatMap(Int.init).flatMap(IridiumSetupView.Page.init) { IridiumSetupView.firstPage = page }
        WelcomeView.startsSignIn = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_SIGNIN"] != nil
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FAREWELL"] != nil { model.isLeavingIridium27 = true }   // going back from Iridium 27
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_CONSIDERING"] != nil { model.isConsideringIridium27 = true }   // its story, on Iridium 26
        if let names = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_WAITING"] {   // the last button, waiting for these games' updates
            model.previewWaiting(model.isLeavingIridium27 ? .toIridium26(removing: false) : .toIridium27, for: names.split(separator: ",").map(String.init))
        }
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FRIENDS"] != nil {   // Home's Friends, with made-up people; "none" for nobody online, "out" for a Steam that was signed out
            let none = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FRIENDS"] == "none"
            func friend(_ id: UInt64, _ name: String, _ status: Friend.Status, _ game: Int? = nil, _ gameName: String? = nil) -> Friend {
                Friend(id: id, name: name, status: status, isPlaying: game != nil, game: game, gameName: gameName)
            }
            Friends.preview = Friends.List(online: none ? [] : [
                friend(1, "marrow", .online, 730, "Counter-Strike 2"), friend(2, "Juniper", .online, 1422450, "Deadlock"),
                friend(3, "okapi", .online), friend(4, "tin whistle", .lookingToPlay), friend(5, "Saoirse", .away),
            ], offline: 12)
            if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FRIENDS"] == "out" { Friends.preview = Friends.List(online: [], offline: 0, isSignedOut: true) }
        }
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FRIEND"] != nil {   // a friend's page, with made-up games
            FriendProfile.preview = FriendProfile(memberSince: "April 3, 2019", played: [
                .init(id: 1422450, name: "Deadlock", recent: 31.4, total: 412, picture: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/1422450/header.jpg")),
                .init(id: 730, name: "Counter-Strike 2", recent: 6.2, total: 1830, picture: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/730/header.jpg")),
                .init(id: 1332010, name: "Stray", recent: 0.8, total: 9, picture: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/1332010/header.jpg")),
            ])
            model.panel = .friend(Friend(id: 2, name: "Juniper", status: .online, isPlaying: true, game: 1422450, gameName: "Deadlock"))
        }
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_SALE"] != nil { model.isBrowsingSale = true }   // with --install: the page of the sale that is on
        if let preview {   // the page of a game that isn't installed
            Task { @MainActor in
                await model.loadDiscover()
                model.previewing = await Store.games([preview], filtered: false).first
            }
        }
        var news: News?, all: [News] = []
        if let post {   // "<app id>" for its newest, "<app id>/<post id>", or "<app id>/all" for the list
            let parts = post.split(separator: "/")
            Task { @MainActor in
                let found = await News.posts(of: Int(parts[0]) ?? 0)
                all = found
                news = parts.count > 1 && parts[1] != "all" ? found.first { $0.id == parts[1] } : found.first
            }
            for _ in 0..<40 where news == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
        }
        if let screen = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_UNINSTALL"] {   // choosing, all, running or done
            let flow = UninstallFlow()
            (flow.restSize, flow.gamesSize, flow.keepsGames) = (9_400_000_000, 149_000_000_000, screen != "all")
            if screen == "running" { (flow.phase, flow.step, flow.fraction) = (.running, "Removing Iridium", 0.5) }
            if screen == "done" { (flow.phase, flow.freed) = (.done, 9_400_000_000) }
            model.uninstall = flow
        }
        if let app = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_SAVES"].flatMap(Int.init) {   // which save to keep
            model.panel = .saveConflict(SaveConflict(game: app,
                                                     name: Library.scan().first { $0.id == app }?.name ?? "Game",
                                                     mac: Date().addingTimeInterval(-52 * 60), cloud: Date().addingTimeInterval(-26 * 3600)))
        }
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_MODS"] != nil, let game = model.viewedGame { model.panel = .mods(game) }   // with --game
        if let problem = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_REPORT"], let game = model.viewedGame {   // with --game: start, slow, or nothing chosen yet
            model.panel = .report(game, ProblemReport.Problem(rawValue: problem))
        }
        if let app = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_SYNC"].flatMap(Int.init) {   // saves that couldn't be synced
            model.panel = .syncFailed(game: app, name: Library.scan().first { $0.id == app }?.name ?? "Game")
        }
        if let app = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_AGREEMENTS"].flatMap(Int.init) {   // a game's license panel
            model.panel = .agreements(game: app, name: Library.scan().first { $0.id == app }?.name ?? "Game", list: Agreements.all(for: app))
        }
        if let news { model.panel = .news(post!.hasSuffix("/all") ? Reading(game: news.game, name: "Game", posts: all) : Reading(game: news.game, name: nil, post: news)) }
        if let game, ProcessInfo.processInfo.environment["PORT_SNAPSHOT_ACHIEVEMENTS"] != nil { model.panel = .achievements(game: game, name: Library.scan().first { $0.id == game }?.name ?? "Game", at: nil) }
        if let file = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_UPDATE"], let notes = try? String(contentsOfFile: file, encoding: .utf8) {
            let page = URL(string: "https://github.com/\(Updater.repository)/releases/latest")!
            model.panel = .update(Update(version: "9.9", notes: notes, page: page, archive: page, signature: page, size: 196_300_000))
        }
        let base = news != nil ? AnyView(RootView()) : settings != nil ? AnyView(settings!.content.formStyle(.grouped).background(Color(white: 0.12))) : install || preview != nil ? AnyView(DiscoverView()) : AnyView(RootView())
        let root = base.environment(model).frame(width: size.width, height: size.height).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(more ? 9 : useDemo || game != nil || post != nil ? 4 : 1))   // long enough for poster art to arrive
        if let app = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_NEWS"].flatMap(Int.init) {   // a game's latest update post
            Task { @MainActor in
                if let post = await News.posts(of: app, count: 10).first(where: \.isUpdate) {
                    model.open(.news(Reading(game: app, name: Library.scan().first { $0.id == app }?.name, post: post)))
                }
            }
        }
        if let wait = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_WAIT"].flatMap(Double.init) { RunLoop.main.run(until: Date().addingTimeInterval(wait)) }
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        if ProcessInfo.processInfo.environment["PORT_SNAPSHOT_STAGE"] != nil {   // setup's colours around it, as on a screen, without what shows through
            try? stage(around: image, size: size)?.write(to: URL(fileURLWithPath: path))
            return
        }
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func stage(around window: NSBitmapImageRep, size: NSSize) -> Data? {
        let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117), view = BackdropView(frame: screen)
        guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(screen.width), pixelsHigh: Int(screen.height), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: picture) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSColor(white: 0.12, alpha: 1).setFill()
        screen.fill()
        view.layer?.render(in: context.cgContext)
        let place = NSRect(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2, width: size.width, height: size.height)
        NSBezierPath(roundedRect: place, xRadius: 12, yRadius: 12).addClip()
        window.draw(in: place)
        return picture.representation(using: .png, properties: [:])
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
