import AppKit
import Observation

/// The app's state: setup, the installed games, what is running, and the actions the window offers.
@MainActor @Observable
final class AppModel {
    /// What a game is doing, shown on its poster and in the status bar.
    enum GameState: Equatable {
        case starting(String)
        case playing
        /// On its way out: asked to quit, or its window has closed, and its processes are still there.
        case quitting
        /// Running, but it never opened a window: it has hung while starting.
        case stuck
    }

    let setup = SetupModel()
    let mods = Mods()
    /// The stores besides Steam. Empty, and costing nothing, until one is connected.
    let stores = Stores()
    private(set) var games: [Game] = []
    private(set) var states: [Int: GameState] = [:]
    private(set) var steamIsRunning = false
    private(set) var engineIsRunning = false
    /// A newer engine that is here but can't take over while Steam runs on the old one: its version.
    private(set) var waitingEngine: String?
    /// `finishEngineUpdate` is under way.
    private(set) var isFinishingEngineUpdate = false
    /// `EngineKind.active`, for the window to follow. It changes only while nothing runs (`followEngineChoice`).
    private(set) var engineInUse = EngineKind.iridium26
    /// Iridium 26 was chosen while Iridium 27 is in use: the window says what switching back means before it happens.
    var isLeavingIridium27 = false
    /// "Move to Iridium 27…" from Settings: its story, shown on Iridium 26. Nothing changes until its last button.
    var isConsideringIridium27 = false
    /// A move or a going back asked for while a game was updating, carried out once no game is (`switchEngine`).
    private(set) var waitingSwitch: EngineSwitch?
    /// The move was confirmed: once Port is on Iridium 27, its setup starts by itself.
    private var startsMoveOnArrival = false
    /// Whether Iridium 27 can be chosen, looked at again with everything else, so Settings notices it arriving.
    private(set) var iridium27IsAvailable = EngineKind.iridium27IsAvailable
    var settings = Settings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if settings.motionBlur != oldValue.motionBlur { settings.motionBlur.tellEngine() }
            if settings.competitive != oldValue.competitive { settings.tellEngineAboutCompetitive() }
            if settings.appIcon != oldValue.appIcon { settings.appIcon.apply() }
            if settings.libraryStyle != oldValue.libraryStyle { viewing = nil }
            ScrollGlide.isOn = settings.smoothScrolling
            if settings.showInGamesApp != oldValue.showInGamesApp { updateShortcuts() }
            if settings.engine != oldValue.engine, !isDemo { Task { await refresh() } }   // `followEngineChoice`
        }
    }
    var error: String? { didSet { if error == nil { failedToStart = nil }; if error != nil, oldValue == nil, settings.problemSound, !isDemo { Sounds.play(Sounds.problem) } } }
    /// The game `error` is about, when it is one that didn't start.
    private(set) var failedToStart: Game?
    /// When a game's window was first there, and when a game went away right after that without being asked to.
    @ObservationIgnored private var windowSince: [Int: Date] = [:]
    @ObservationIgnored private var closedEarly: [Int: Date] = [:]
    /// The settings popover; the toolbar button and ⌘, both open it.
    /// The Discover page is showing, for finding something to install.
    var isDiscovering = false { didSet { if !isDiscovering { (previewing, isBrowsingSale) = (nil, false) } } }
    /// The game opened from there.
    var previewing: StoreGame?
    /// What the account has, and what the store is showing. Nil until they have been looked up.
    private(set) var catalog: Catalog?
    private(set) var shelves: [Store.Shelf]?
    private var shelvesLoaded: Date?
    /// The sale that is on across Steam, if one is, and the rows of its page once that has been opened.
    private(set) var sale: Store.Sale?
    private(set) var saleShelves: [Store.Shelf]?
    private var saleShelvesLoaded: Date?
    /// The sale's page is showing, opened from its card on the Discover page.
    var isBrowsingSale = false
    /// The game whose page is showing in place of the grid.
    var viewing: Int? { didSet { if viewing != nil { isDiscovering = false } } }
    /// A game's page opens with More Info already showing; only used for rendering it to an image.
    var showsMoreInfo = false
    /// What is open over the window, such as a post.
    var panel: Panel?
    /// A newer Port to download.
    let updater = Updater()
    var viewedGame: Game? { viewing.flatMap { id in games.first { $0.id == id } } }
    let isDemo: Bool

    private let discord = DiscordPresence()
    /// The game Discord is currently showing, so the status is only sent when it changes.
    private var gameOnDiscord: Int?
    private var didTidy = false
    /// When each game that Steam has no record of was first found missing.
    private var missingSince: [Int: Date] = [:]
    /// Games seen on their way here, for the sound when they are done.
    private var installing: Set<Int> = []
    /// The games that last had their shortcuts made, so that happens only when the list changes.
    private var shortcutState: [String]?
    /// Goes up when game icons were made again, for the lists that show them.
    private(set) var iconsMade = 0
    private var shortcutWork: Task<Void, Never>?
    /// A game asked for from outside Port, before Port had looked at what is installed.
    private var requested: Int?
    /// The same, for a mod.
    private var requestedMod: ModLink?
    /// Steam was started only to run a game, as opposed to being opened by hand.
    private var steamIsOnlyForGames = false
    private var didWarmUp = false
    private var idleSince: Date?
    /// Set while Port is being uninstalled. Nothing else runs then: it would put files back.
    var uninstall: UninstallFlow?
    private var strandedSince: Date?
    private var warmUp: Task<Void, Never>?
    /// When this Port started Steam. A Steam that is still coming up can lose a launch it is handed.
    private var steamStarted: Date?
    private var launchStarted: [Int: Date] = [:]
    private var launches: [Int: Task<Void, Never>] = [:]
    /// What Port started itself, for games that Steam doesn't start (`Engine.start`).
    private var programs: [Int: Process] = [:]
    /// The engine runs a game that didn't need Steam, and Steam hasn't been started in this session.
    private var steamIsAbsent = false
    /// Counts presses of stop, so that a start still getting ready when one came can tell.
    private var stopsAsked = 0
    /// Launches that were cancelled after Steam had been asked, until the game can no longer turn up.
    private var callingOff: [Int: Task<Void, Never>] = [:]
    /// How far a launch has got. It only ever moves forward, so the status never seems to go back a step
    /// while Steam comes up or the game hands over from its own launcher.
    private enum LaunchStep: Int, Comparable {
        case steam, game, loading
        static func < (first: LaunchStep, second: LaunchStep) -> Bool { first.rawValue < second.rawValue }
    }
    private var launchStep: [Int: LaunchStep] = [:]
    /// When Steam was asked to start each game.
    private var handedToSteam: [Int: Date] = [:]
    /// What a Steam that was already running was asked, for each launch, so that it can be asked again.
    private var askedOfRunningSteam: [Int: [String]] = [:]
    private var askedAgain: [Int: Int] = [:]
    /// Launches during which Steam has been up, so its absence means that it has closed and not that it is still coming.
    private var sawSteam: Set<Int> = []
    /// Launches that are waiting for an answer in one of Steam's windows.
    private var asksInSteam: Set<Int> = []
    /// License agreements just accepted in Port, to hand to Steam before it starts the game.
    private var agreed: [Int: [Agreement]] = [:]
    /// Games whose launch had to restart Steam first, so the status says so.
    private var restartsSteam: Set<Int> = []
    /// True while the old Steam is on its way out, when its last processes shouldn't count as Steam being up.
    private var steamIsStopping = false
    private var firstSeen: [Int: Date] = [:]
    private var windowSeen: Set<Int> = []
    /// When each game was asked to quit, with Command-Q in the game or from Port, and since when its window has been gone.
    private var quitAsked: [Int: Date] = [:]
    private var windowGone: [Int: Date] = [:]
    /// Games that have been quitting for long enough to offer ending them outright.
    private(set) var slowToQuit: Set<Int> = []
    /// Games that were asked to quit and kept their window, and when. For a while after, Quit ends them outright.
    private var stayedOpen: [Int: Date] = [:]

    /// Something that would close a game that is open, waiting for a yes.
    enum Question: Equatable {
        /// Starting this game means restarting Steam, which closes the others.
        case restart(for: Game, closing: [String])
        case stop(closing: [String])
    }
    var question: Question?
    private var quitWatch: Task<Void, Never>?
    private var steamHider: Task<Void, Never>?
    private var steamRaiser: Task<Void, Never>?
    /// The person opened Steam, or Steam was let forward to ask something: its windows are left as Steam wants them.
    private var steamWasOpened = false
    private var steamBackTender: Task<Void, Never>?

    /// - Parameter demo: sample games, for rendering the window without a real library.
    init(demo: [Game]? = nil) {
        isDemo = demo != nil
        games = demo ?? []
        if let demo, demo.count > 1, ProcessInfo.processInfo.environment["PORT_SNAPSHOT_LIBRARY"] == nil {
            states[demo[0].id] = .starting("Launching…")
            states[demo[1].id] = .playing
        }
        // For a snapshot of a launch that got stuck (`PORT_SNAPSHOT_STUCK=1`): the first sample game.
        if let first = demo?.first, ProcessInfo.processInfo.environment["PORT_SNAPSHOT_STUCK"] != nil { states[first.id] = .stuck }
        guard demo == nil else { return }
        stores.tell = { [weak self] in self?.error = $0 }
        EngineKind.active = Self.engineToStartWith(settings.engine)
        engineInUse = EngineKind.active
        setup.refresh()
        // A newer Iridium 27 than the one installed is fetched in the background, and replaces it before Steam next starts.
        Task.detached(priority: .background) { await Cellar.fetchNewerIridium27() }
        // The engine says so when Command-Q is pressed in a game.
        DistributedNotificationCenter.default().addObserver(forName: .init("PortGameQuitting"), object: nil, queue: .main) { [weak self] note in
            guard let pid = (note.object as? String).flatMap({ Int32($0) }) else { return }
            Task { @MainActor in self?.gameIsQuitting(pid) }
        }
    }

    private func gameIsQuitting(_ pid: Int32) {
        Task {
            let snapshot = await Task.detached(priority: .userInitiated) { Engine.snapshot() }.value
            // Quit from Steam's Dock icon: only its window process hears it, and Steam would start that again and
            // show its window. With no game open, that window is kept hidden, or Steam is asked to shut down.
            // The program is the first word that names an .exe: Iridium 26 shows it with its Windows path, Iridium 27
            // as "steam.exe -applaunch …" with none.
            // A game that has just been quit can still be on its way out; that doesn't count as open.
            if let command = snapshot.programs.first(where: { $0.pid == pid })?.command.lowercased(),
               let program = command.components(separatedBy: ".exe").first?.split(whereSeparator: { $0 == "\\" || $0 == "/" }).last,
               ["steam", "steamwebhelper"].contains(String(program)),
               !games.contains(where: { snapshot.processes(of: $0).contains(pid) }) {
                guard !states.values.contains(where: { $0 != .quitting }) else {
                    Steam.note("port: Steam was quit from the Dock while a game is open, so Steam was left to deal with it")
                    return
                }
                // Kept in the background for games: Steam stays up, out of sight, as it comes back. Otherwise it goes.
                if keepsSteamReady, settings.keepSteamInBackground, Steam.hasSignedIn {
                    Steam.note("port: Steam was quit from the Dock; it stays running out of sight")
                    steamIsOnlyForGames = true
                    steamCameWithGame = false
                    keepSteamHidden(for: .seconds(30))
                } else {
                    Steam.note("port: Steam was quit from the Dock, so Steam is shut down")
                    await runSteam(["-shutdown"])
                }
                return
            }
            guard let game = games.first(where: { snapshot.processes(of: $0).contains(pid) }), states[game.id] == .playing else { return }
            quitAsked[game.id] = Date()
            states[game.id] = .quitting
            watchQuitting()
        }
    }

    /// Looks more often while a game is quitting, so the button goes back to Play as soon as it is gone.
    private func watchQuitting() {
        guard quitWatch == nil else { return }
        quitWatch = Task {
            for _ in 0..<75 {
                try? await Task.sleep(for: .milliseconds(400))
                await refresh()
                if !states.values.contains(.quitting) { break }
            }
            quitWatch = nil
        }
    }

    /// Steam is up only so that games start faster, with no window of its own.
    var steamIsInBackground: Bool { steamIsRunning && steamIsOnlyForGames }
    var needsSetup: Bool { !isDemo && (!setup.isComplete || setup.isOnScreen) }
    /// True while something is starting, so the window checks more often.
    var isBusy: Bool { !launchStarted.isEmpty || states.values.contains(.quitting) }

    /// The answers on their way to Steam about cloud saves, for each game whose launch is being made again.
    private var cloudAnswers: [Int: SteamDoor.Reply] = [:]
    /// The launches that Steam's log says have stopped at a question about cloud saves.
    private var cloudQuestions: [Int: SteamDoor.CloudQuestion] = [:]
    /// What each game was last started with, to start it the same way again.
    private var startedWith: [Int: [String]] = [:]
    /// Whether the Steam that starts next has the door open, and whether the one running has. See `SteamDoor`.
    private var opensDoorNext = false
    private var doorIsOpen = false

    /// A launch has stopped at a question about cloud saves. The first time, Port asks. The second time is the launch
    /// made again after the answer, with Steam's door open: the answer is handed over and the game starts. A launch made
    /// again can stop at the other question instead, which the answer isn't for: then Port asks that one.
    private func askAboutCloud(_ game: Game, _ question: SteamDoor.CloudQuestion) {
        guard let reply = cloudAnswers.removeValue(forKey: game.id), reply.question == question else {
            Task {
                let times = question == .conflict ? await Task.detached { Steam.saveTimes(of: game.id) }.value : (mac: nil, cloud: nil)
                guard launchStarted[game.id] != nil else { return }   // called off meanwhile
                NSApp.activate()
                soundQuestion()
                switch question {
                case .conflict: open(.saveConflict(SaveConflict(game: game.id, name: game.name, mac: times.mac, cloud: times.cloud)))
                case .syncFailed: open(.syncFailed(game: game.id, name: game.name))
                }
            }
            return
        }
        Task {
            for _ in 0..<10 {   // the door opens a little after Steam's log speaks
                if let waiting = await SteamDoor.waiting().first(where: { $0.game == game.id && $0.cloudQuestion == question }) {
                    if await SteamDoor.answer(waiting, with: reply) { return }
                    break
                }
                try? await Task.sleep(for: .milliseconds(700))
                guard launchStarted[game.id] != nil else { return }
            }
            showSteam()   // Steam couldn't be told: its own window asks, as it always has
            soundQuestion()
        }
    }

    /// Whoever pressed Play may have looked away by now.
    private func soundQuestion() { if settings.questionSound { Sounds.play(Sounds.question) } }

    /// The player answered. Steam only takes the answer through its door, and the door is only opened for this: Steam
    /// is started again with it open and the launch is made again. With another game open, which a restart would
    /// close, Steam's own window asks.
    func answer(_ id: Int, with reply: SteamDoor.Reply) {
        closePanel()
        guard launchStarted[id] != nil, let game = games.first(where: { $0.id == id }) else { return }
        cloudAnswers[id] = reply
        if doorIsOpen { asksInSteam.insert(id); return askAboutCloud(game, reply.question) }
        if !launchAgain(id, openingDoor: true) { cloudAnswers[id] = nil; showSteam() }
    }

    /// Syncing failed and the player wants it tried again: with a Steam started afresh, as one that has lost its
    /// connection fails every time. Should it fail again, Port asks again.
    func syncAgain(_ id: Int) {
        closePanel()
        guard launchStarted[id] != nil else { return }
        if !launchAgain(id, openingDoor: false) { showSteam() }
    }

    /// Restarts Steam and makes a launch again as it was made. False when that would close another game.
    private func launchAgain(_ id: Int, openingDoor: Bool) -> Bool {
        guard openGames(except: id).isEmpty, let arguments = startedWith[id] else { return false }
        opensDoorNext = openingDoor
        asksInSteam.remove(id)
        askedOfRunningSteam[id] = nil
        askedAgain[id] = nil
        sawSteam.remove(id)
        restartsSteam.insert(id)
        launches[id]?.cancel()
        launches[id] = Task {
            await stopAndWait(keeping: id)
            guard !Task.isCancelled else { return }
            steamIsOnlyForGames = arguments.contains("-silent"); steamCameWithGame = true
            handedToSteam[id] = Date()
            if arguments.contains("-silent") { keepSteamHidden(for: .seconds(40)) }   // before Steam is there to show anything
            await runSteam(arguments)
        }
        states[id] = .starting("Restarting Steam…")
        return true
    }

    func askInSteam() {
        closePanel()
        showSteam()
    }

    /// The panel was closed without an answer: Port stops waiting for the launch.
    func dontPlay(_ id: Int) {
        guard !isDemo, let game = games.first(where: { $0.id == id }) else { return }
        if doorIsOpen {
            Task { if let waiting = await SteamDoor.waiting().first(where: { $0.game == game.id }) { await SteamDoor.cancel(waiting) } }
        }
        cancel(game)
    }

    /// A game is being played and nothing else is going on. Port then leaves the Mac to the game: macOS says when
    /// the game's processes end (`watchExits`), so there is no need to keep looking.
    var isOnlyPlaying: Bool { !isBusy && !states.isEmpty && states.values.allSatisfy { $0 == .playing } }
    private var exitWatchers: [Int32: DispatchSourceProcess] = [:]

    /// Keeps one watcher on each process of the games being played. When one ends Port looks right away, and once
    /// more a moment later, for what Steam does about it.
    private func watchExits(_ snapshot: Engine.Snapshot) {
        let playing = Set(games.filter { states[$0.id] == .playing }.flatMap { snapshot.processes(of: $0) })
        for pid in exitWatchers.keys.filter({ !playing.contains($0) }) { exitWatchers.removeValue(forKey: pid)?.cancel() }
        for pid in playing where exitWatchers[pid] == nil {
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            source.setEventHandler { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    self.exitWatchers.removeValue(forKey: pid)?.cancel()
                    await self.refresh()
                    // No game left: the resolution is Port's setting again, whatever the last game left it at.
                    if !self.states.values.contains(.playing), !self.session.stamp.isEmpty {
                        Engine.restoreRenderScale(self.session.renderScale, session: self.session.stamp)
                    }
                    try? await Task.sleep(for: .milliseconds(1500))
                    await self.refresh()
                }
            }
            exitWatchers[pid] = source
            source.resume()
        }
    }

    // MARK: Keeping up with what is on disk and what is running

    func refresh() async {
        guard !isDemo, uninstall == nil else { return }
        iridium27IsAvailable = EngineKind.iridium27IsAvailable
        if let waiting = waitingSwitch, previewUpdating.isEmpty, updatingGames.isEmpty, states.isEmpty { switchEngine(waiting) }
        if wantedEngine != EngineKind.active { await followEngineChoice() }
        setup.refresh()
        guard setup.isComplete else { return }
        stores.open()
        let handed = handedToSteam.filter { launchStarted[$0.key] != nil }
        let (scanned, snapshot, questions, heard, aboutCloud) = await Task.detached(priority: .utility) {
            (Library.scan(), Engine.snapshot(), Steam.launchesAwaitingAnswer(handed), Steam.launchesHeard(handed), Steam.launchesWithCloudQuestion(handed))
        }.value
        cloudQuestions = aboutCloud
        let found = keepingBrieflyMissing(stores.games(with: scanned))
        if found != games {
            tellOfFinishedDownloads(found)
            games = found
            let ids = found.map(\.id)   // so that pressing Play doesn't have to wait for Steam's cache to be read
            Task.detached(priority: .utility) { ids.forEach { _ = Agreements.all(for: $0) } }
            Library.tellEngineAboutMetalFX(found)
        }
        if engineIsRunning != snapshot.isRunning || !didTidy {   // tidy the cellar at launch and after each session
            if !snapshot.isRunning { Cellar.tidy() }
            didTidy = true
        }
        engineIsRunning = snapshot.isRunning
        if !engineIsRunning { doorIsOpen = false }
        steamIsRunning = !snapshot.steam.isEmpty
        if steamIsRunning || !engineIsRunning { steamIsAbsent = false }
        else if games.contains(where: { $0.store != .steam && !snapshot.processes(of: $0).isEmpty })
            || stores.connected.contains(where: { $0.program?.processes(in: snapshot).isEmpty == false }) { steamIsAbsent = true }   // from before Port was opened
        noteLaunchers(snapshot)
        if !isFinishingEngineUpdate {
            let waiting = engineIsRunning ? await Task.detached(priority: .utility) { Cellar.waitingEngine() }.value : nil
            if waiting != waitingEngine { waitingEngine = waiting }
        }
        serverPid = snapshot.server
        if awaitingSession, let pid = snapshot.server {   // the first look after starting Steam records which session is ours
            session.server = Int(pid)
            awaitingSession = false
        }
        updateStates(snapshot, questions: questions, heard: heard)
        // Also while a game is only starting: Steam may have updated it a moment ago, and it hasn't read its files yet.
        await mods.mend(games.filter { game in
            guard game.isInstalled, !game.isUpdating else { return false }
            switch states[game.id] {
            case nil, .starting: return true
            case .playing, .quitting, .stuck: return false
            }
        })
        watchExits(snapshot)
        GameMode.set(states.values.contains(.playing))
        updateDiscord()
        updateShortcuts()
        playRequested()
        startRequestedInstalls()
        warmUpSteam()
        stopSteamIfIdle()
        endStrandedHelpers(snapshot)
    }

    // MARK: Launchers of other stores

    /// The stores whose own launcher is running. Always empty unless such a store is connected.
    private(set) var runningLaunchers: Set<StoreKind> = []
    /// Those that Port started only for a game. Nobody has asked for the window, so they may go when Port does.
    private var launchersOnlyForGames: Set<StoreKind> = []

    private func noteLaunchers(_ snapshot: Engine.Snapshot) {
        let running = Set(stores.connected.filter { $0.program?.isRunning(in: snapshot) == true }.map(\.kind))
        if running != runningLaunchers { runningLaunchers = running }
        let starting = Set(launchStarted.keys.map(StoreKind.init(of:)))
        launchersOnlyForGames.formIntersection(running.union(starting))
    }

    /// One was opened by hand, or is downloading something.
    private var launchersHaveWork: Bool {
        !runningLaunchers.subtracting(launchersOnlyForGames).isEmpty
            || games.contains { !$0.isInstalled && runningLaunchers.contains($0.store) }
    }

    /// For snapshots.
    func previewLauncher(_ kind: StoreKind) { runningLaunchers.insert(kind) }

    /// Runs a program of a store's in the session that is on, or in a new one.
    /// - Parameter program: the launcher whose window is to come to the front once it is there.
    func run(_ launch: StoreLaunch, raising program: StoreProgram? = nil) async throws {
        await warmUp?.value
        guard await beginSession() != nil else { throw CancellationError() }
        _ = try begin(launch)
        if let program { raise(program) }
    }

    /// Opens a store's own window, starting its launcher if needed.
    func openLauncher(of store: any GameStore) {
        guard !isDemo else { return }
        launchersOnlyForGames.remove(store.kind)
        Task {
            do { try await run(store.opening(), raising: store.program) } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }

    func stopLauncher(of store: any GameStore) {
        guard let program = store.program, !isDemo else { return }
        Task {
            await Task.detached { program.stop() }.value
            await refresh()
        }
    }

    private func begin(_ launch: StoreLaunch, adding more: @autoclosure () -> [String] = []) throws -> Process {
        let process = try Engine.start(StoreLaunch.windowsPath(launch.program.path), launch.takesArguments ? launch.arguments(adding: more()) : launch.arguments(adding: []),
                                       in: launch.directory, extra: launch.environment, overrides: launch.overrides, log: launch.log,
                                       frameRateCounter: settings.frameRateCounter, recordsFreezes: settings.recordsFreezes,
                                       fullScreen: settings.fullScreen, renderScale: renderScale, session: session.stamp)
        if !engineIsRunning { steamIsAbsent = true }
        engineIsRunning = true
        return process
    }

    /// Starts a store's launcher ahead of a game and waits until it can be asked for one. Asked too early, it opens and
    /// forgets the game. One that never seems ready is asked all the same.
    private func readyLauncher(of store: any GameStore) async throws {
        guard let program = store.program else { return }
        func look() async -> Engine.Snapshot { await Task.detached { Engine.snapshot(noOlderThan: 1) }.value }
        if program.isRunning(in: await look()) { return }
        launchersOnlyForGames.insert(store.kind)
        _ = try begin(store.opening())
        for _ in 0..<60 {
            try await Task.sleep(for: .seconds(1))
            if program.isReady(in: await look()) { return try await Task.sleep(for: .seconds(5)) }   // it signs in meanwhile
        }
    }

    /// macOS lets only the app in front hand that place over, and that is Port. Does nothing while the person is elsewhere.
    private func raise(_ program: StoreProgram) {
        Task {
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(300))
                guard NSApp.isActive else { continue }
                let ready = await Task.detached { program.processes(in: Engine.snapshot(noOlderThan: 1)).filter { Engine.hasWindow([$0]) } }.value
                guard NSApp.isActive, let app = Engine.apps().first(where: { ready.contains($0.processIdentifier) }) else { continue }
                NSApp.yieldActivation(to: app)
                app.activate(from: .current, options: .activateAllWindows)
                return
            }
        }
    }

    /// Steam has quit, but a browser helper of its is still there, using a processor core and keeping the engine
    /// up. Give Steam a moment in case it is only restarting itself, then end what is left.
    private func endStrandedHelpers(_ snapshot: Engine.Snapshot) {
        let helpers = snapshot.strandedHelpers
        guard !helpers.isEmpty else { strandedSince = nil; return }
        guard let since = strandedSince else { strandedSince = Date(); return }
        if Date().timeIntervalSince(since) > 10 { helpers.forEach { kill($0, SIGKILL) }; strandedSince = nil }
    }

    /// Steam replaces a game's record whenever something about it changes, such as when it is started, and for a
    /// moment there is none to read. A game is gone only once it has been missing for a while; until then it is
    /// kept as it was. Uninstalling from Port takes it off the list directly.
    private func keepingBrieflyMissing(_ scanned: [Game]) -> [Game] {
        let present = Set(scanned.map(\.id)), now = Date()
        missingSince = missingSince.filter { !present.contains($0.key) }
        let kept = games.filter { game in
            guard !present.contains(game.id) else { return false }
            let since = missingSince[game.id] ?? now
            missingSince[game.id] = since
            return now.timeIntervalSince(since) < 10
        }
        guard !kept.isEmpty else { return scanned }
        return (scanned + kept).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Plays a sound and shows a notification when a game that was still being installed is all here. One that finished while Port was closed
    /// says nothing, and neither does an update of a game that was already installed.
    private func tellOfFinishedDownloads(_ found: [Game]) {
        // Two looks at the library can overlap and the older one land last; a game that was here a moment ago isn't new.
        let here = Set(games.filter(\.isInstalled).map(\.id))
        let finished = found.filter { $0.isInstalled && !$0.isUpdating && installing.contains($0.id) }
        installing.formIntersection(found.map(\.id))   // an install that was called off
        installing.subtract(finished.map(\.id))
        let started = found.filter { !$0.isInstalled && !here.contains($0.id) && !installing.contains($0.id) }
        installing.formUnion(started.map(\.id))
        if !started.isEmpty, settings.downloadNotice { DownloadNotice.shared.askPermission() }
        guard !finished.isEmpty else { return }
        settings.downloadSound.play()
        if settings.downloadNotice { DownloadNotice.shared.show(finished) }
    }

    /// Keeps Discord's status in step with what is being played.
    private func updateDiscord() {
        let playing = settings.showOnDiscord ? games.first { states[$0.id] == .playing } : nil
        guard playing?.id != gameOnDiscord else { return }
        gameOnDiscord = playing?.id
        let started = playing.flatMap { firstSeen[$0.id] } ?? Date()
        Task {
            if let playing {
                await discord.show(playing.name, since: started, image: await Artwork.remoteURL(for: playing.id))
            } else {
                await discord.clear()
            }
        }
    }

    /// The status for a launch that has reached `step`, or the later step it had already reached.
    private func starting(_ id: Int, at step: LaunchStep) -> GameState {
        let step = StoreKind(of: id) == .steam ? step.rawValue : max(step, .game).rawValue   // the others don't wait for Steam
        launchStep[id] = LaunchStep(rawValue: max(launchStep[id]?.rawValue ?? 0, step))
        switch launchStep[id] {
        case .loading: return .starting("Loading…")
        case .game:
            if let store = stores.store(of: id), store.program != nil, !runningLaunchers.contains(store.kind) { return .starting("Starting \(store.kind.title)…") }
            return .starting("Launching…")
        default: return .starting(restartsSteam.contains(id) ? "Restarting Steam…" : "Starting Steam…")
        }
    }

    /// Offers to report a game that was over within seconds of its window opening, when nobody asked it to quit. It gets
    /// a moment first, since a launcher closes the same way before its game opens. Quitting from the game's own menu
    /// looks the same too, but takes longer than this to reach.
    private func noticeClosing(_ game: Game, now: Date, steamIsUp: Bool) {
        let id = game.id
        if let since = windowSince.removeValue(forKey: id), now.timeIntervalSince(since) < 20, quitAsked[id] == nil, steamIsUp {
            closedEarly[id] = now
        }
        guard let closed = closedEarly[id], now.timeIntervalSince(closed) > 8 else { return }
        closedEarly[id] = nil
        if steamIsUp, launchStarted[id] == nil, panel == nil, error == nil { open(.report(game, .closed)) }
    }

    private func updating(_ game: Game) -> String {
        "Updating\(game.downloadFraction.map { $0 > 0 ? " \(Int($0 * 100))%" : "" } ?? "")…"
    }

    /// Works out each game's state from its processes. It never ends a game; only `quit` does that.
    private func updateStates(_ snapshot: Engine.Snapshot, questions: Set<Int>, heard: Set<Int>) {
        let steamIsUp = !snapshot.steam.isEmpty && !steamIsStopping
        let now = Date()
        for game in games {
            let id = game.id
            let processes = snapshot.processes(of: game)
            if callingOff[id] != nil { states[id] = nil; windowSince[id] = nil; closedEarly[id] = nil; continue }
            guard !processes.isEmpty else {
                noticeClosing(game, now: now, steamIsUp: steamIsUp || game.store != .steam)
                if game.store != .steam, windowSeen.contains(id), let since = firstSeen[id] { PlayLog.add(id, from: since, to: now) }
                firstSeen[id] = nil
                windowSeen.remove(id)
                quitAsked[id] = nil
                windowGone[id] = nil
                slowToQuit.remove(id)
                stayedOpen[id] = nil
                guard let started = launchStarted[id] else { states[id] = nil; continue }
                guard game.store == .steam else {
                    // Its program has ended and so has everything else, or nothing has come of it for a long while.
                    // A store's launcher may be waiting for someone to sign in or to agree to something, so it gets longer.
                    let launcher = stores.store(of: id).flatMap { $0.program == nil ? nil : $0.kind.title }
                    let isOver = programs[id].map { !$0.isRunning } == true && !snapshot.isRunning && now.timeIntervalSince(started) > 10
                    if game.isUpdating {
                        launchStarted[id] = now
                        states[id] = .starting(updating(game))
                    } else if isOver || now.timeIntervalSince(started) > (launcher == nil ? 120 : 300) {
                        launchStarted[id] = nil
                        states[id] = nil
                        failedToStart = game
                        error = "\(game.name) didn't start." + (launcher.map { " Open \($0) to see what it needs." } ?? "")
                    } else {
                        states[id] = starting(id, at: .game)
                    }
                    continue
                }
                if steamIsUp, handedToSteam[id] != nil { sawSteam.insert(id) }
                if sawSteam.contains(id), !snapshot.isRunning {   // Steam was closed, and the launch went with it
                    launchStarted[id] = nil
                    states[id] = nil
                    continue
                }
                // A running Steam takes up a launch within a second or two. One that has said nothing for a while
                // didn't hear: it is asked once more, and if that goes unheard too it is restarted with the launch.
                if steamIsUp, let handed = handedToSteam[id], let arguments = askedOfRunningSteam[id], !heard.contains(id),
                   !game.isUpdating, now.timeIntervalSince(handed) > 15 {
                    let tries = askedAgain[id, default: 0]
                    askedAgain[id] = tries + 1
                    launchStarted[id] = now
                    if tries == 0 {
                        handedToSteam[id] = now
                        Task { await runSteam(arguments) }
                    } else {
                        askedOfRunningSteam[id] = nil   // the Steam it goes to next is a new one
                        sawSteam.remove(id)
                        launches[id]?.cancel()
                        launches[id] = Task {
                            await stopAndWait(keeping: id)
                            guard !Task.isCancelled else { return }
                            steamIsOnlyForGames = arguments.contains("-silent"); steamCameWithGame = true
                            handedToSteam[id] = Date()
                            if arguments.contains("-silent") { keepSteamHidden(for: .seconds(40)) }
                            await runSteam(arguments)
                        }
                        states[id] = .starting("Restarting Steam…")
                        continue
                    }
                }
                if questions.contains(id) {
                    // Steam won't go on until this is answered, so stop hiding it. Once is enough: it may be moved aside.
                    if asksInSteam.insert(id).inserted {
                        if settings.asksForSteam, let question = cloudQuestions[id] { askAboutCloud(game, question) } else { showSteam(); soundQuestion() }
                    }
                    launchStarted[id] = now
                    states[id] = .starting("Steam needs an answer")
                    continue
                }
                asksInSteam.remove(id)
                if game.isUpdating {
                    // Steam updates a game before it will start it. That can take a while, so say so and keep waiting.
                    launchStarted[id] = now
                    states[id] = .starting(updating(game))
                } else if now.timeIntervalSince(started) > 120 {
                    launchStarted[id] = nil
                    states[id] = nil
                    failedToStart = game
                    error = "\(game.name) didn't start. Open Steam to see what it needs."
                } else {
                    states[id] = starting(id, at: steamIsUp ? .game : .steam)
                }
                continue
            }

            if firstSeen[id] == nil { firstSeen[id] = now }
            let hasWindow = Engine.hasWindow(processes)
            closedEarly[id] = nil   // a launcher that made way for its game
            if hasWindow { windowSeen.insert(id); if windowSince[id] == nil { windowSince[id] = now } }
            if windowSeen.contains(id) {   // it may be minimized or on another Space by now, and is still being played
                launchStarted[id] = nil
                if hasWindow { windowGone[id] = nil } else if windowGone[id] == nil { windowGone[id] = now }
                // A game that was asked and still has its window after a while has said no, or is asking first.
                if let asked = quitAsked[id], hasWindow, now.timeIntervalSince(asked) > 8 { quitAsked[id] = nil; stayedOpen[id] = now }
                let since = [quitAsked[id], windowGone[id].flatMap { now.timeIntervalSince($0) > 1.5 ? $0 : nil }].compactMap { $0 }.min()
                states[id] = since == nil ? .playing : .quitting
                if let since, now.timeIntervalSince(since) > 10 { slowToQuit.insert(id) } else { slowToQuit.remove(id) }
                if since != nil { watchQuitting() }
            } else if now.timeIntervalSince(firstSeen[id] ?? now) > 60 {
                // A slow game can still turn up after this; it then counts as playing like any other.
                launchStarted[id] = nil
                states[id] = .stuck
            } else {
                // Still coming up. Count the wait from now, in case a launcher exits before the game appears.
                if launchStarted[id] != nil { launchStarted[id] = now }
                states[id] = starting(id, at: .loading)
            }
        }
    }

    /// With "Keep Steam in the background" on, Steam is started out of sight when Port opens, so Play doesn't have
    /// to wait for it. It stays until Port quits. A Mac short of memory needs it for the game, so there Steam
    /// starts with a game and stops after it.
    /// "Close Steam when no game is open" asks for the same on any Mac.
    private var keepsSteamReady: Bool { ProcessInfo.processInfo.physicalMemory >= 16 << 30 && !settings.closeSteamWhenIdle }
    /// Steam was started by pressing Play and nobody has opened it by hand since. It may be in plain sight.
    private var steamCameWithGame = false

    /// Steam is downloading or updating something, or is about to.
    private var steamHasWork: Bool { games.contains { $0.store == .steam && ($0.isUpdating || !$0.isInstalled) } }

    private func stopSteamIfIdle() {
        let busy = !states.isEmpty || steamHasWork || launchersHaveWork
        let mayStop = settings.closeSteamWhenIdle ? steamIsOnlyForGames || steamCameWithGame : settings.keepSteamInBackground && steamIsOnlyForGames
        guard !keepsSteamReady, mayStop, engineIsRunning, !busy else { idleSince = nil; return }
        if let idleSince {
            if Date().timeIntervalSince(idleSince) > 30 { stop() }
        } else {
            idleSince = Date()
        }
    }

    private func warmUpSteam() {
        guard !didWarmUp else { return }
        didWarmUp = true
        guard keepsSteamReady, settings.keepSteamInBackground, Steam.hasSignedIn, !engineIsRunning, games.contains(where: { $0.store == .steam }), launchStarted.isEmpty else { return }
        steamIsOnlyForGames = true
        warmUp = Task {
            keepSteamHidden(for: .seconds(40))
            await runSteam(["-silent"])
        }
    }

    /// Whether to offer `finishEngineUpdate`. Not while a game is open or starting, which the restart would close.
    var offersEngineUpdate: Bool { isFinishingEngineUpdate || waitingEngine != nil && states.isEmpty && launchStarted.isEmpty && adding == nil }

    /// Restarts Steam so that the newer engine takes over. Steam comes back as it was: out of sight, or with its window.
    /// Play waits for it, as it does for the Steam that Port starts when it opens.
    func finishEngineUpdate() {
        guard offersEngineUpdate, !isFinishingEngineUpdate, !steamIsStopping else { return }
        isFinishingEngineUpdate = true
        let showsWindow = !steamIsOnlyForGames && steamApps().contains { !$0.isHidden && Engine.hasWindow([$0.processIdentifier]) }
        let before = warmUp
        warmUp = Task {
            defer { isFinishingEngineUpdate = false }
            await before?.value
            await stopAndWait()
            steamIsOnlyForGames = !showsWindow
            if showsWindow { showSteam() } else { keepSteamHidden(for: .seconds(60)) }
            await runSteam([showsWindow ? "steam://open/main" : "-silent"])
            waitingEngine = await Task.detached { Cellar.waitingEngine() }.value   // still there if the old one wouldn't stop
        }
    }

    /// For snapshots (`PORT_SNAPSHOT_ENGINE_UPDATE=27.4`, or `finishing`).
    func previewEngineUpdate(_ version: String) {
        states = [:]
        (engineIsRunning, steamIsRunning, waitingEngine, isFinishingEngineUpdate) = (true, true, version, version == "finishing")
    }

    /// Port is quitting. Takes the Steam it keeps in the background along, unless it is being used: a game is
    /// open, something is downloading, or Steam was opened by hand.
    func portWillQuit() {
        let busy = !states.isEmpty || steamHasWork || launchersHaveWork
        for game in games where game.store != .steam && windowSeen.contains(game.id) {   // the rest counts from when Port is opened again
            if let since = firstSeen[game.id] { PlayLog.add(game.id, from: since, to: Date()) }
        }
        stores.connected.forEach { $0.quit() }
        if steamIsOnlyForGames || (!steamIsRunning && !launchersOnlyForGames.isEmpty), engineIsRunning, !busy, uninstall == nil { Engine.stopEverything() }
        GameMode.set(false)   // nothing would turn it off later; a game left open gets it back when Port is opened again
        Steam.letWindowsBe()
    }

    /// Keeps the Games app's entries in step with what is installed, and the icons the Dock shows while each game runs.
    /// On Iridium 27 only the icons: its games stay out of the Games app, since nothing there yet tells Games they ran.
    private func updateShortcuts() {
        guard !isDemo, setup.isComplete, FileManager.default.fileExists(atPath: Paths.steam.path) else { return }
        let installed = games.filter(\.isInstalled), portIcon = settings.appIcon.rawValue
        let shown = settings.showInGamesApp ? installed : [], syncsGamesApp = EngineKind.active == .iridium26
        let state = [IconStore.style, portIcon, "\(settings.showInGamesApp)", "\(syncsGamesApp)"] + installed.map { "\($0.id) \($0.name)" }.sorted()
        guard state != shortcutState else { return }
        shortcutState = state
        let previous = shortcutWork
        shortcutWork = Task.detached(priority: .utility) { [weak self] in
            await previous?.value   // one at a time, in order
            GameShortcuts.noteIDs(of: installed)
            if IconStore.refresh(installed.map(\.id), portIcon: portIcon), let self { await MainActor.run { self.iconsMade += 1 } }
            _ = IconStore.refreshPrograms()
            if syncsGamesApp { GameShortcuts.sync(shown) }
        }
    }

    // MARK: Actions

    /// Starts the game whose shortcut was opened. Only an installed game can be asked for, and nothing else can.
    func open(_ url: URL) {
        guard !isDemo else { return }
        if let link = ModLink(url) {
            requestedMod = link
            if !games.isEmpty { playRequested() }
            return
        }
        if let id = GameShortcuts.game(in: url, to: "game") { viewing = id }
        guard let id = GameShortcuts.game(in: url) else { return }
        requested = id
        if !games.isEmpty { playRequested() }   // otherwise after the first look at the library
    }

    private func playRequested() {
        if let link = requestedMod { requestedMod = nil; addMod(link) }
        guard let id = requested else { return }
        requested = nil
        if let game = games.first(where: { $0.id == id }) {
            viewing = settings.libraryStyle == .sidebar ? id : nil
            play(game)
        } else {
            error = "That game isn't installed in Port anymore."
        }
    }

    /// The answer from Port's own license panel: remembers it and starts the game.
    func agree(to list: [Agreement], for id: Int) {
        closePanel()
        guard let game = games.first(where: { $0.id == id }) else { return }
        agreed[id] = list
        play(game)
    }

    /// - Parameter closingOthers: the person has agreed that the games that are open get closed for this one.
    func play(_ game: Game, closingOthers: Bool = false) {
        if states[game.id] == .quitting || (states[game.id] == nil && game.cantRun) { return }
        // Two games can be open at once. But when Steam has to be restarted first, because a setting changed since
        // it started, every open game goes with it, and that is for the person to decide.
        if !closingOthers, states[game.id] == nil, engineIsRunning, !sessionIsCurrent {
            let open = openGames(except: game.id)
            if !open.isEmpty { question = .restart(for: game, closing: open); return }
        }
        quitAsked[game.id] = nil
        if states[game.id] == .playing {   // already running: bring it forward instead of starting a second copy
            let processes = Set(Engine.snapshot().processes(of: game))
            Engine.apps().filter { processes.contains($0.processIdentifier) }.forEach { $0.activate() }
            return
        }
        guard launchStarted[game.id] == nil else { return }
        if let store = stores.store(of: game.id) { return play(game, from: store) }
        guard game.store == .steam else { return }   // of a store that was just disconnected
        // A game that asks for its license to be accepted: Port asks, in place of a window of Steam's. Steam only
        // takes the answer while it isn't running, so with another game open the question is left to Steam.
        let accepted = agreed.removeValue(forKey: game.id)
        if accepted == nil, !isDemo, states.isEmpty {
            let pending = Agreements.pending(for: game.id)
            if !pending.isEmpty { open(.agreements(game: game.id, name: game.name, list: pending)); return }
        }
        callingOff.removeValue(forKey: game.id)?.cancel()
        launchStarted[game.id] = Date()
        launchStep[game.id] = nil
        handedToSteam[game.id] = nil
        askedOfRunningSteam[game.id] = nil
        askedAgain[game.id] = nil
        sawSteam.remove(game.id)
        asksInSteam.remove(game.id)
        cloudAnswers[game.id] = nil
        // Settings reach games through Steam's environment, so a Steam that Port didn't start with the
        // current ones has to be restarted first. So does one that has been signed out from elsewhere, unless that
        // would close another game: it doesn't sign in again by itself, and the game would start without Steam.
        let signedOut = engineIsRunning && !steamIsAbsent && openGames(except: game.id).isEmpty && Steam.wasSignedOutElsewhere(since: steamStarted)
        if signedOut { Steam.note("port: Steam was signed out by a sign-in elsewhere, so it is started again") }
        let restart = engineIsRunning && (!sessionIsCurrent || accepted != nil || signedOut)
        if restart { restartsSteam.insert(game.id) } else { restartsSteam.remove(game.id) }
        states[game.id] = starting(game.id, at: steamIsRunning && !restart ? .game : .steam)
        let quiet = settings.keepSteamInBackground && Steam.hasSignedIn
        launches[game.id] = Task {
            await warmUp?.value
            if restart, !Task.isCancelled { await stopAndWait(keeping: game.id) }
            if let accepted, !Task.isCancelled, await Task.detached(operation: { !Engine.snapshot().isRunning }).value {
                // If this doesn't take, Steam asks in its own window as it always has.
                try? Agreements.accept(accepted, for: game.id)
            }
            while !Task.isCancelled, let steamStarted, engineIsRunning, Date().timeIntervalSince(steamStarted) < 8 {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else {   // called off before Steam heard of it
                launchStarted[game.id] = nil
                states[game.id] = nil
                return
            }
            // This launch is what starts Steam. After a restart, `engineIsRunning` can't say so: a look at what is running
            // that began before the old Steam was gone may have set it again. The new Steam was then taken for one opened
            // by hand, and its window came up over the game a minute later.
            if restart { engineIsRunning = false; steamIsRunning = false }
            if !engineIsRunning || steamIsAbsent { steamIsOnlyForGames = quiet; steamCameWithGame = true }
            let arguments = (quiet ? ["-silent"] : []) + ["-applaunch", String(game.id)] + game.launchArguments + displayArguments(for: game)
            if engineIsRunning, !steamIsAbsent { askedOfRunningSteam[game.id] = arguments }
            startedWith[game.id] = arguments
            handedToSteam[game.id] = Date()
            if settings.fullScreen != .desktop { bringForward(game) }   // Classic does what 1.1 did
            if quiet { keepSteamHidden(for: .seconds(60)) }   // watching before Steam is asked, so it is hidden as it comes forward
            await runSteam(arguments)
        }
    }

    /// Starts a game from another store: Port asks the store what to start it with, and starts it itself. It shares the
    /// session with Steam and its games when there is one, and otherwise begins one that Steam can join later.
    private func play(_ game: Game, from store: any GameStore) {
        callingOff.removeValue(forKey: game.id)?.cancel()
        programs.removeValue(forKey: game.id)
        launchStarted[game.id] = Date()
        launchStep[game.id] = nil
        let restart = engineIsRunning && !sessionIsCurrent
        states[game.id] = starting(game.id, at: .game)
        let last = launches[game.id]
        launches[game.id] = Task {
            await last?.value
            await warmUp?.value
            do {
                let launch = try await store.launch(game)
                if restart, !Task.isCancelled { await stopAndWait(keeping: game.id) }
                if restart { engineIsRunning = false; steamIsRunning = false }
                guard !Task.isCancelled, await beginSession() != nil, !Task.isCancelled, launchStarted[game.id] != nil else {
                    if !Task.isCancelled { launchStarted[game.id] = nil; states[game.id] = nil }
                    return
                }
                launchStarted[game.id] = Date()
                try await readyLauncher(of: store)
                guard !Task.isCancelled, launchStarted[game.id] != nil else { return }
                launchStarted[game.id] = Date()
                if settings.fullScreen != .desktop { bringForward(game) }
                programs[game.id] = try begin(launch, adding: game.launchArguments + displayArguments(for: game))
            } catch {
                guard !Task.isCancelled else { return }
                launchStarted[game.id] = nil
                states[game.id] = nil
                self.error = "\(game.name) didn't start. \(error.localizedDescription)"
            }
        }
    }

    /// Hands the keyboard and mouse to a game once its window is there. macOS doesn't let an app bring itself to the
    /// front, so the one in front, where Play was pressed, has to. Does nothing once the person has gone elsewhere.
    /// Port lets each of the game's processes come forward as soon as it is there, and the game then does so itself as
    /// its window opens, as Wine asks for it. That is how the game gets its full-screen space: brought forward from
    /// outside a moment later, macOS turned the space down. Steam used to hand over the front this way, while its
    /// launching box was in front; now it stays out of sight (engine/companion/hide.m). Only a game that still isn't in
    /// front a little after its window opened is brought forward from here.
    private func bringForward(_ game: Game) {
        Task {
            let end = Date().addingTimeInterval(120)
            var allowed: Set<Int32> = [], readySince: Date?
            while Date() < end, states[game.id] != nil, launches[game.id]?.isCancelled != true {
                if NSApp.isActive {
                    let (all, ready) = await Task.detached(priority: .userInitiated) {
                        let all = Engine.snapshot(noOlderThan: 1).processes(of: game)
                        return (all, all.filter { Engine.hasWindow([$0]) })
                    }.value
                    let apps = Engine.apps()
                    if apps.contains(where: { all.contains($0.processIdentifier) && $0.isActive }) { return }
                    for app in apps where all.contains(app.processIdentifier) && !allowed.contains(app.processIdentifier) {
                        NSApp.yieldActivation(to: app)
                        allowed.insert(app.processIdentifier)
                    }
                    if NSApp.isActive, let app = apps.first(where: { ready.contains($0.processIdentifier) && $0.activationPolicy == .regular }) {
                        if let readySince, Date().timeIntervalSince(readySince) >= 2 {
                            NSApp.yieldActivation(to: app)
                            app.activate(from: .current)
                            return
                        }
                        readySince = readySince ?? Date()
                    }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// Quits a game, or calls off its launch when it hasn't come up yet.
    func end(_ game: Game) {
        if case .starting = states[game.id] { cancel(game) } else { quit(game) }
    }

    /// Calls off a launch. Steam can't be told to forget one it has been handed, and starts the game a little later
    /// all the same, so for a while the game is ended as soon as it turns up.
    func cancel(_ game: Game) {
        launches.removeValue(forKey: game.id)?.cancel()
        // A store's launcher that has been asked for the game is the same.
        let asked = stores.store(of: game.id)?.program != nil && programs[game.id] != nil ? launchStarted[game.id] : nil
        endNow(game)
        guard let handed = handedToSteam.removeValue(forKey: game.id) ?? asked else { return }
        callingOff[game.id]?.cancel()
        callingOff[game.id] = Task {
            var end = max(handed, Date()).addingTimeInterval(60)
            while !Task.isCancelled, Date() < end {
                let found = await Task.detached(priority: .userInitiated) { Engine.snapshot().processes(of: game) }.value
                guard !Task.isCancelled else { return }   // Play was pressed again
                if !found.isEmpty {
                    found.forEach { kill($0, SIGKILL) }
                    end = min(end, Date().addingTimeInterval(10))   // a launcher may have started something more
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            if !Task.isCancelled { callingOff[game.id] = nil }
        }
    }

    /// Quits a running game. The first time it is asked to close, as Command-Q in the game asks, so that it can
    /// save. A game that is already quitting, or that was asked a moment ago and is still there, has frozen or
    /// isn't listening, and is ended outright.
    func quit(_ game: Game) {
        guard states[game.id] == .playing, !wasAskedAndStayed(game.id) else { forceQuit(game); return }
        quitAsked[game.id] = Date()
        states[game.id] = .quitting
        watchQuitting()
        Task.detached(priority: .userInitiated) {
            Engine.askToClose(Engine.snapshot().programs(of: game).map(\.command))
        }
    }

    /// What a button that ends this game does now, in its own words: `quit` asks once, then ends it outright.
    func quitWording(for game: Game) -> String {
        states[game.id] == .quitting || wasAskedAndStayed(game.id) ? "Force Quit" : "Quit Game"
    }

    /// True for a minute after a game was asked to quit and kept its window.
    func wasAskedAndStayed(_ id: Int) -> Bool {
        stayedOpen[id].map { Date().timeIntervalSince($0) < 60 } ?? false
    }

    /// Ends a running game outright, without a chance to save. It shows as quitting until its processes are gone.
    func forceQuit(_ game: Game) {
        let wasOpen = states[game.id] == .playing || states[game.id] == .quitting
        endNow(game)
        stayedOpen[game.id] = nil
        guard wasOpen else { return }
        quitAsked[game.id] = Date()
        states[game.id] = .quitting
        watchQuitting()
    }

    /// The names of the games that are open, for asking before something closes them.
    private func openGames(except id: Int? = nil) -> [String] {
        games.filter { $0.id != id && (states[$0.id] == .playing || states[$0.id] == .quitting) }.map(\.name)
    }

    /// Stops Steam, asking first when that would close a game.
    func askToStop() {
        let open = openGames()
        if open.isEmpty { stop() } else { question = .stop(closing: open) }
    }

    /// The person said yes to `question`.
    func confirm() {
        defer { question = nil }
        switch question {
        case .restart(let game, _): play(game, closingOthers: true)
        case .stop: stop()
        case nil: break
        }
    }

    private func endNow(_ game: Game) {
        Engine.snapshot().processes(of: game).forEach { kill($0, SIGKILL) }
        if let program = programs.removeValue(forKey: game.id), program.isRunning { program.terminate() }
        launchStarted[game.id] = nil
        states[game.id] = nil
    }

    /// Ends a game that hung while starting and launches it again.
    func restart(_ game: Game) {
        endNow(game)
        firstSeen[game.id] = nil
        Task {
            try? await Task.sleep(for: .seconds(2))   // Steam has to notice that the game is gone first
            play(game)
        }
    }

    /// Brings Steam's window up, starting Steam if needed.
    func openSteam() {
        steamIsOnlyForGames = false; steamCameWithGame = false
        showSteam()
        Task { await runSteam(["steam://open/main"]) }
    }

    /// Shows Steam's sign-in window and nothing else of Steam: started this way, it stays in the background once that is done.
    func signInToSteam() {
        steamIsOnlyForGames = false; steamCameWithGame = false   // so that nothing hides or stops it meanwhile
        showSteam()
        Task { await runSteam(engineIsRunning ? ["steam://open/main"] : ["-silent"]) }
    }

    /// Signing in has worked: Steam goes back to the background, and Port to the front.
    func didSignIn() {
        steamIsOnlyForGames = true
        keepSteamHidden(for: .seconds(30))
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Installs a game the account already has, without showing Steam. Steam has to start again to notice, which
    /// waits until no game is open.
    func install(_ game: OwnedGame) {
        guard !games.contains(where: { $0.id == game.id }) else { return }
        if let store = stores.store(of: game.id) {
            store.install(game.id, besides: games.filter { $0.store != game.store }.map(\.folder.lastPathComponent))
            return showInstall(game)
        }
        let free = Self.freeSpace
        if game.size > 0, let free, game.size > free {
            let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
            error = "\(game.name) needs \(size(game.size)), and this Mac has \(size(free)) free."
            return
        }
        do {
            try Cellar.requestInstall(game)
            awaitingDownload[game.id] = .distantFuture
            steamNeedsToNotice = true
            showInstall(game)
        } catch {
            self.error = "Couldn't install \(game.name): \(error.localizedDescription)"
        }
    }

    private func showInstall(_ game: OwnedGame) {
        Task {
            await refresh()
            isDiscovering = false
            viewing = settings.libraryStyle == .sidebar ? game.id : nil   // where its progress shows
        }
    }

    /// Disconnects a store. Its installed games leave the library, and stay on the disk for if it is connected again.
    func disconnect(_ store: any GameStore) async {
        await stores.disconnect(store)
        if let viewing, StoreKind(of: viewing) == store.kind { self.viewing = nil }
        if let previewing, StoreKind(of: previewing.id) == store.kind { self.previewing = nil }
        games.removeAll { $0.store == store.kind }
        await refresh()
    }

    /// The games on every account that is signed in, whether or not they are on this Mac.
    var ownedGames: [OwnedGame] {
        let steam = catalog?.games ?? []
        let others = stores.connected.flatMap(\.owned)
        return others.isEmpty ? steam : (steam + others).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Looks up what the Discover page shows. The store is asked again after an hour.
    func loadDiscover() async {
        catalog = await Task.detached(priority: .userInitiated) { Catalog.load() }.value
        for store in stores.connected { Task { await store.load() } }
        if let shelvesLoaded, shelves?.isEmpty == false, Date().timeIntervalSince(shelvesLoaded) < 3600 { return }
        async let onNow = Store.sale()
        let found = await Store.shelves(), sale = await onNow
        guard !Task.isCancelled else { return }
        shelves = found
        if !found.isEmpty { self.sale = sale }   // offline, the card stays as it was
        shelvesLoaded = Date()
    }

    /// Looks up the rows of the sale's page. Like the Discover page, asked again after an hour.
    func loadSale() async {
        if let saleShelvesLoaded, saleShelves?.isEmpty == false, Date().timeIntervalSince(saleShelvesLoaded) < 3600 { return }
        let found = await Store.saleShelves()
        guard !Task.isCancelled else { return }
        saleShelves = found
        saleShelvesLoaded = Date()
    }

    /// Opens an owned game's page at once with what Steam has cached, then with the rest from the store.
    func preview(_ game: OwnedGame) {
        guard game.store == .steam else {
            previewing = StoreGame(id: game.id, name: game.name, summary: nil, isFree: false, price: nil, discount: nil, reviews: nil,
                                   poster: game.poster, capsule: nil, banner: Artwork.banner(for: game.id), mayNotRun: false)
            return
        }
        previewing = StoreGame(id: game.id, name: game.name, summary: nil, isFree: false, price: nil, discount: nil, reviews: nil,
                               poster: game.poster, capsule: nil,
                               banner: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(game.id)/library_hero.jpg"), mayNotRun: false)
        Task {
            if let full = await Store.games([game.id], filtered: false).first, previewing?.id == game.id { previewing = full }
        }
    }

    static var freeSpace: Int64? {
        (try? Paths.home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    /// Installs that have been asked for and haven't begun, with when Steam was started to see to them.
    private var awaitingDownload: [Int: Date] = [:]
    private var steamNeedsToNotice = false

    private func startRequestedInstalls() {
        for game in games where game.isInstalled || game.bytesToDownload > 0 { awaitingDownload[game.id] = nil }
        for (id, asked) in awaitingDownload where Date().timeIntervalSince(asked) > 150 {
            awaitingDownload[id] = nil
            if let game = games.first(where: { $0.id == id }) { error = "Steam hasn't started downloading \(game.name). Open Steam to see what it needs." }
        }
        guard steamNeedsToNotice, states.isEmpty, !steamIsStopping else { return }
        steamNeedsToNotice = false
        startSteamForDownloads()
    }

    /// Starts Steam again out of sight; it carries on with whatever isn't finished.
    private func startSteamForDownloads() {
        Task {
            await warmUp?.value
            if engineIsRunning { await stopAndWait() }
            steamIsOnlyForGames = true
            keepSteamHidden(for: .seconds(40))
            await runSteam(["-silent"])
            for id in awaitingDownload.keys { awaitingDownload[id] = Date() }
        }
    }

    /// The free game being added to the account.
    private(set) var adding: Int?

    /// Adds a free game to the account and installs it, without showing Steam: it is started out of sight with a
    /// request for the license. (A Steam that is already running would take the request too, but opens its window.)
    /// Should the game not turn up, Steam's own window takes over.
    func get(_ game: StoreGame) {
        guard adding == nil else { return }
        guard states.isEmpty else { error = "Quit your game first. Steam has to start again to add \(game.name)."; return }
        adding = game.id
        confirmingInSteam = nil
        Task {
            defer { adding = nil }
            if let owned = await turnsUp(game, within: 0) { return install(owned) }   // on the account from before
            await warmUp?.value
            if engineIsRunning { await stopAndWait() }
            steamIsOnlyForGames = true
            keepSteamHidden(for: .seconds(45))
            await runSteam(["-silent", "+app_license_request", String(game.id)])
            if let owned = await turnsUp(game, within: 15) { return install(owned) }
            // Steam may keep a new license to itself until it closes, and only writes it down when it closes by itself.
            let stops = stopsAsked
            await runSteam(["-shutdown"])
            if let owned = await turnsUp(game, within: 20, orUntilSteamCloses: true) { return install(owned) }
            guard stops == stopsAsked else { return }   // stopped by hand meanwhile
            confirmingInSteam = game.id
            install(game.id)
        }
    }

    /// The free game that Steam's own window is asking about, so that its page can say why Steam came up.
    private(set) var confirmingInSteam: Int?

    /// Looks for a game among those on the account, at once and then once a second. Steam can have the license written
    /// down without the game's details; those are then made up from the store's.
    private func turnsUp(_ game: StoreGame, within seconds: Int, orUntilSteamCloses: Bool = false) async -> OwnedGame? {
        for second in 0...seconds {
            if second > 0 { try? await Task.sleep(for: .seconds(1)) }
            let hasClosed = orUntilSteamCloses ? await Task.detached { Engine.snapshot().steam.isEmpty }.value : false
            let found = await Task.detached(priority: .userInitiated) { Catalog.load() }.value
            catalog = found
            if let owned = found.games.first(where: { $0.id == game.id }) { return owned }
            if found.licensed.contains(game.id), let owned = OwnedGame(licensed: game) { return owned }
            if hasClosed { return nil }
        }
        return nil
    }

    /// Asks Steam to install an app; Steam shows its own confirmation. For one the account doesn't have yet.
    func install(_ id: Int) {
        steamIsOnlyForGames = false; steamCameWithGame = false
        showSteam()
        Task { await runSteam(["steam://install/\(id)"]) }
    }

    /// Deletes a game's files. Steam keeps its own record of what is installed, so it is stopped first.
    func delete(_ game: Game) {
        guard states[game.id] == nil else { error = "Quit \(game.name) before uninstalling it."; return }
        if let store = stores.store(of: game.id) {
            Task {
                do {
                    if let removal = try store.removal(of: game) { return try await run(removal, raising: store.program) }   // the game goes once that is done
                    try await store.remove(game)
                    games.removeAll { $0.id == game.id }
                } catch {
                    self.error = "Couldn't uninstall \(game.name): \(error.localizedDescription)"
                }
            }
            return
        }
        guard states.isEmpty else { error = "Quit the game that's running before uninstalling another."; return }
        Task {
            if engineIsRunning { await stopAndWait() }
            do {
                try Cellar.delete(game)
                games.removeAll { $0.id == game.id }
                awaitingDownload[game.id] = nil
                if games.contains(where: { $0.store == .steam && !$0.isInstalled }) { startSteamForDownloads() }   // stopping Steam paused the rest
            } catch {
                self.error = "Couldn't uninstall \(game.name): \(error.localizedDescription)"
            }
        }
    }

    /// Stops Steam and every game, and calls off every launch that is still on its way.
    /// - Parameter launch: a launch that is doing the stopping itself, and carries on afterwards.
    func stop(keeping launch: Int? = nil) {
        stopsAsked += 1
        // A launch waiting for Steam would otherwise start Steam again a moment after it was stopped.
        for (id, task) in launches where id != launch { task.cancel() }
        launches = launches.filter { $0.key == launch }
        handedToSteam.removeAll()
        steamIsOnlyForGames = false; steamCameWithGame = false
        steamStarted = nil
        idleSince = nil
        launchStarted.removeAll()
        states.removeAll()
        programs.removeAll()
        steamIsAbsent = false
        runningLaunchers = []; launchersOnlyForGames = []
        for id in windowSince.keys where StoreKind(of: id) != .steam { windowSince[id] = nil }   // closed by this, and not by themselves
        Engine.stopEverything()
        GameMode.set(false)
        steamIsRunning = false
        engineIsRunning = false
        doorIsOpen = false
    }

    /// Takes effect the next time Steam starts, which is when the cellar is updated to match.
    func setRetina(_ on: Bool) {
        settings.retina = on
        guard states.isEmpty else { return }   // a game is open; the next Play restarts Steam instead
        Task { if engineIsRunning { await stopAndWait() } }
    }

    /// Puts every setting back to how Port comes.
    func resetSettings() {
        let (retina, ratings) = (settings.retina, settings.ratings)
        settings = Settings()
        settings.ratings = ratings   // an opinion, not a setting
        if retina != settings.retina { setRetina(settings.retina) }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: Which engine

    /// Back to Iridium 26, from the page that says what that means. Iridium 27 is left set up unless asked to remove
    /// its Steam, which waits until that Steam has stopped, and takes only its cellar. The engine stays, so moving
    /// again later is the same as the first time; Iridium 26's folders are never touched.
    private func leaveIridium27(removing: Bool) {
        isLeavingIridium27 = false
        settings.engine = .iridium26
        guard removing else { return }
        Task.detached(priority: .utility) {
            let deadline = Date().addingTimeInterval(120)
            while Date() < deadline {
                if EngineKind.active == .iridium26, !EngineKind.iridium27.isRunning() { break }
                try? await Task.sleep(for: .seconds(1))
            }
            guard EngineKind.active == .iridium26, !EngineKind.iridium27.isRunning() else { return }
            Self.deleteFolders(of: .iridium27, keepingEngine: true)
        }
    }

    /// An engine's own two folders, by their own names and only inside Port's folder; never the engine in use.
    /// Whoever calls it has made sure nothing of that engine runs.
    nonisolated static func deleteFolders(of kind: EngineKind, keepingEngine: Bool = false) {
        guard EngineKind.active != kind else { return }
        let files = FileManager.default, home = Paths.home.standardizedFileURL.path + "/"
        let names = kind == .iridium27 ? ["Cellar 27", "Iridium 27"] : ["Cellar", "Iridium"]
        for folder in [Paths.cellar(for: kind)] + (keepingEngine ? [] : [Paths.engine(for: kind)])
        where folder.standardizedFileURL.path.hasPrefix(home) && names.contains(folder.lastPathComponent) {
            try? files.removeItem(at: folder)
        }
    }

    /// Iridium 26's folders, kept as they were on the day of the move. Gone once removed.
    /// Iridium 27's setup is a move from Iridium 26, and not Port's first setup on this Mac.
    var isMovingToIridium27: Bool { engineInUse == .iridium27 && Paths.hasIridium26Steam }
    var hasIridium26Backup: Bool { FileManager.default.fileExists(atPath: Paths.cellar(for: .iridium26).path) }

    /// What removing the backup would free: its folders, less the games Iridium 27 still has clones of, whose space
    /// the two share. `du` counts a clone in full, so the shared games are taken off by hand. Slow; call off the main thread.
    nonisolated static func iridium26BackupSize() -> Int64 {
        func kilobytes(_ url: URL) -> Int64 {
            guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
            let out = Shell.output("/usr/bin/du", ["-sk", url.path])
            return Int64(out.split(separator: "\t").first ?? "") ?? 0
        }
        let old = Paths.cellar(for: .iridium26)
        var total = kilobytes(old) + kilobytes(Paths.engine(for: .iridium26))
        let oldGames = old.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps/common")
        let newGames = Paths.cellar(for: .iridium27).appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps/common")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: oldGames.path)) ?? []
        where FileManager.default.fileExists(atPath: newGames.appendingPathComponent(name).path) {
            total -= kilobytes(oldGames.appendingPathComponent(name))
        }
        return max(0, total) * 1024
    }

    /// Deletes Iridium 26's engine and cellar: only from Iridium 27, only while neither engine runs anything, and only
    /// those two folders by their own names. True once they are gone.
    func removeIridium26Backup() async -> Bool {
        guard EngineKind.active == .iridium27, states.isEmpty, launchStarted.isEmpty, !setup.isRunning else { return false }
        return await Task.detached(priority: .utility) {
            guard !EngineKind.iridium26.isRunning(), !EngineKind.iridium27.isRunning() else { return false }
            Self.deleteFolders(of: .iridium26)
            return !FileManager.default.fileExists(atPath: Paths.cellar(for: .iridium26).path)
        }.value
    }

    enum EngineSwitch: Equatable { case toIridium27, toIridium26(removing: Bool) }

    /// Games Steam is downloading or updating right now. Other stores' don't count: they aren't in either engine's cellar.
    var updatingGames: [Game] { games.filter { $0.store == .steam && $0.isUpdating } }

    /// The games that are open, by name.
    var openGameNames: [String] { states.keys.compactMap { id in games.first { $0.id == id }?.name } }

    /// The last button of the move, or of going back. Never while a game is open (the pages say to quit it first).
    /// While Steam is updating a game it waits for the update to finish, unless `anyway`: then Steam is stopped in
    /// the middle, and the update carries on the next time that engine's Steam runs.
    func switchEngine(_ change: EngineSwitch, anyway: Bool = false) {
        guard states.isEmpty, launchStarted.isEmpty else { return }
        if !anyway, !updatingGames.isEmpty { waitingSwitch = change; return }
        waitingSwitch = nil
        switch change {
        case .toIridium27:
            guard iridium27IsAvailable else { return }
            startsMoveOnArrival = true
            settings.engine = .iridium27
        case .toIridium26(let removing):
            leaveIridium27(removing: removing)
        }
        Task { await refresh() }
    }

    /// Names of the games being updated, for the pages that wait for them.
    var updatingNames: [String] { updatingGames.isEmpty ? previewUpdating : updatingGames.map(\.name) }
    private var previewUpdating: [String] = []

    /// For snapshots of those pages (`PORT_SNAPSHOT_WAITING=Deadlock`): waiting for these games' updates.
    func previewWaiting(_ change: EngineSwitch, for names: [String]) { waitingSwitch = change; previewUpdating = names }

    /// Back from waiting for an update, staying on the page.
    func stopWaitingToSwitch() { waitingSwitch = nil }

    /// Port's window was closed. On the move's story or the going-back page, before anything was confirmed, that
    /// means not now: the pages go, so Settings offers them again and the window opens on the library. A move that
    /// was confirmed carries on, and its setup is there when the window opens again.
    func windowClosed() {
        guard waitingSwitch == nil, !startsMoveOnArrival, isConsideringIridium27 || isLeavingIridium27 else { return }
        cancelEngineSwitch()
    }

    /// Not now, after all: the move's story or the going-back page closes, and nothing has changed.
    func cancelEngineSwitch() {
        waitingSwitch = nil
        isConsideringIridium27 = false
        isLeavingIridium27 = false
    }

    /// First run, before anything is set up: the engine is chosen on setup's own page, and taken at once.
    func chooseEngineForSetup(_ kind: EngineKind) {
        guard needsSetup, !setup.isRunning, EngineKind.forced == nil else { return }
        let wanted: EngineKind = kind == .iridium27 && EngineKind.iridium27IsAvailable ? .iridium27 : .iridium26
        settings.engine = wanted
        guard wanted != EngineKind.active, !engineIsRunning else { return }
        EngineKind.active = wanted
        engineInUse = wanted
        setup.refresh()
    }

    /// The engine the setting asks for, when it can have it.
    var wantedEngine: EngineKind {
        EngineKind.forced ?? (settings.engine == .iridium27 && EngineKind.iridium27IsAvailable ? .iridium27 : .iridium26)
    }

    /// The engine Port opens with: the one chosen, unless the other one's Steam is still running from before, which
    /// Port goes on with until it stops.
    private static func engineToStartWith(_ choice: EngineKind) -> EngineKind {
        if let forced = EngineKind.forced { return forced }
        let wanted: EngineKind = choice == .iridium27 && EngineKind.iridium27IsAvailable ? .iridium27 : .iridium26
        let other: EngineKind = wanted == .iridium26 ? .iridium27 : .iridium26
        return other.isRunning() ? other : wanted
    }

    /// The setting asks for the other engine. Its Steam is stopped once no game is open, as for any setting that
    /// takes a restart, and then everything Port shows comes from the other engine's own cellar: its games, its
    /// Steam, and its setup if it has never been set up.
    private func followEngineChoice() async {
        guard states.isEmpty, launchStarted.isEmpty, !steamIsStopping, !setup.isRunning, uninstall == nil else { return }
        if await Task.detached(priority: .userInitiated, operation: { Engine.snapshot().isRunning }).value {
            await stopAndWait()
            return   // the next look switches
        }
        let wanted = wantedEngine
        guard wanted != EngineKind.active, states.isEmpty, launchStarted.isEmpty else { return }
        EngineKind.active = wanted
        engineInUse = wanted
        Drives.forget()
        games = []
        catalog = nil
        missingSince = [:]
        installing = []   // a game half here in one engine can be whole in the other
        viewing = nil
        isDiscovering = false
        (engineIsRunning, steamIsRunning, serverPid, doorIsOpen) = (false, false, nil, false)
        (didTidy, didWarmUp, steamIsOnlyForGames, steamCameWithGame) = (false, false, false, false)
        shortcutState = nil
        setup.refresh()
        if wanted == .iridium27, startsMoveOnArrival {   // straight on with the move the user confirmed
            startsMoveOnArrival = false
            isConsideringIridium27 = false
            if !setup.isComplete { setup.start() }
        }
    }

    // MARK: The Steam session

    /// What the running Steam was started with, remembered across launches of Port.
    private struct Session {
        var server: Int {
            get { UserDefaults.standard.integer(forKey: "session.server") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.server") }
        }
        var frameRateCounter: Bool {
            get { UserDefaults.standard.bool(forKey: "session.frameRateCounter") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.frameRateCounter") }
        }
        /// The session was started by a Port that can change motion blur and MetalFX and log frame times while games run.
        var liveSettings: Bool {
            get { UserDefaults.standard.bool(forKey: "session.liveSettings6") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.liveSettings6") }
        }
        var fullScreen: String {
            get { UserDefaults.standard.string(forKey: "session.fullScreen") ?? FullScreen.desktop.rawValue }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.fullScreen") }
        }
        var recordsFreezes: Bool {
            get { UserDefaults.standard.bool(forKey: "session.recordsFreezes") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.recordsFreezes") }
        }
        /// The session's name, by which its programs agree on a resolution picked in a game (`Engine.restoreRenderScale`).
        var stamp: String {
            get { UserDefaults.standard.string(forKey: "session.stamp") ?? "" }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.stamp") }
        }
        var renderScale: Double {
            get { UserDefaults.standard.object(forKey: "session.renderScale") as? Double ?? 1 }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.renderScale") }
        }
        var retina: Bool {
            get { UserDefaults.standard.bool(forKey: "session.retina") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.retina") }
        }
    }
    private let session = Session()
    private var serverPid: Int32?
    private var awaitingSession = false

    /// True when the running Steam is one Port started, with the settings as they are now.
    private var sessionIsCurrent: Bool {
        guard let serverPid, Int(serverPid) == session.server else { return false }
        return session.frameRateCounter == settings.frameRateCounter && session.liveSettings
            && session.retina == drawsRetina && session.recordsFreezes == settings.recordsFreezes
            && session.fullScreen == settings.fullScreen.rawValue && session.renderScale == renderScale
    }

    /// Retina drawing is used only on a Retina display. On an ordinary one it would draw everything at twice
    /// the size, so Port leaves it off there whatever the setting says, and picks it up again when the main
    /// display changes (at the next Play, since it takes a Steam restart).
    /// The share of the display's resolution games get. Classic full screen uses 1.1's window files, which give all of it.
    private var renderScale: Double { settings.fullScreen == .desktop ? 1 : settings.renderScale }   // both engines: 0042 on Iridium 26, 0127 on 27

    private var drawsRetina: Bool {
        settings.retina && (NSScreen.screens.first?.backingScaleFactor ?? 1) > 1
    }

    /// The size games are offered on the main display, in the numbers the engine uses: pixels with Retina
    /// drawing, points without, and less the notch's strip in Black Bar at Notch. It follows the engine's own sum
    /// (`port_screen_height` in cocoa_display.m).
    private var offeredSize: (width: Int, height: Int)? {
        guard let screen = NSScreen.screens.first else { return nil }
        let scale = (drawsRetina ? screen.backingScaleFactor : 1) * renderScale
        let width = Int((screen.frame.width * scale).rounded())
        var height = Int((screen.frame.height * scale).rounded())
        let notch = screen.safeAreaInsets.top
        if settings.fullScreen == .belowNotch, notch > 0, NSScreen.screens.count == 1 || NSScreen.screensHaveSeparateSpaces {
            height -= Int((Double(height) * notch / screen.frame.height).rounded())
        }
        return (width, height)
    }

    /// A game keeps the size it last ran at, and many keep it when the display is another one: a game that saved
    /// the MacBook's size then shows a corner of its picture on a smaller monitor, as it does on Windows. So when
    /// the main display is not the size it was at this game's last start, the game is started with the new size,
    /// in the words the common engines listen for (Source, Unity, Unreal, RAGE). A game takes the ones it knows
    /// and saves the size itself. Nothing is passed while the display stays the same, so a size chosen in the
    /// game's own settings is kept.
    private func displayArguments(for game: Game) -> [String] {
        guard let size = offeredSize else { return [] }
        let key = "display.\(game.id)", now = "\(size.width)x\(size.height)"
        let before = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.set(now, forKey: key)
        guard let before, before != now else { return [] }
        let (w, h) = (String(size.width), String(size.height))
        return ["-w", w, "-h", h, "-screen-width", w, "-screen-height", h, "-ResX=\(w)", "-ResY=\(h)", "-width", w, "-height", h]
    }

    /// Gets the engine ready for the first program of a session, Steam or a game that doesn't need it. Does nothing in a
    /// session that is already on.
    /// - Returns: whether this is a new session, or nil when it was called off meanwhile.
    private func beginSession() async -> Bool? {
        let newSession = !engineIsRunning
        if newSession {
            let stops = stopsAsked
            await prepareCellar()
            // Getting ready can take a while. Called off or stopped meanwhile: nothing is started after all.
            guard !Task.isCancelled, stops == stopsAsked else { return nil }
            session.frameRateCounter = settings.frameRateCounter
            session.recordsFreezes = settings.recordsFreezes
            session.fullScreen = settings.fullScreen.rawValue
            session.renderScale = renderScale
            session.stamp = String(Int(Date().timeIntervalSince1970))
            session.liveSettings = true
            settings.motionBlur.tellEngine()
            settings.tellEngineAboutCompetitive()
            Library.tellEngineAboutMetalFX(games)
            session.retina = drawsRetina
            awaitingSession = true
        }
        return newSession
    }

    private func runSteam(_ arguments: [String]) async {
        guard let newSession = await beginSession() else { return }
        let startsSteam = newSession || steamIsAbsent
        if startsSteam {
            SteamDoor.set(open: opensDoorNext)   // open for one Steam only, the one that is to be told an answer
            (doorIsOpen, opensDoorNext) = (opensDoorNext, false)
        }
        do {
            try Steam.run(arguments, frameRateCounter: settings.frameRateCounter, recordsFreezes: settings.recordsFreezes, fullScreen: settings.fullScreen, renderScale: renderScale, session: session.stamp, newSession: startsSteam)
            if startsSteam { steamStarted = Date() }
            steamIsAbsent = false
            steamIsRunning = true
            engineIsRunning = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// - Parameter launch: a game being launched, whose launch carries on once Steam has stopped.
    private func stopAndWait(keeping launch: Int? = nil) async {
        stop(keeping: launch)
        if let launch {   // stopping drops every launch; this one is still under way
            launchStarted[launch] = Date()
            states[launch] = starting(launch, at: .steam)
        }
        steamIsStopping = true
        defer { steamIsStopping = false }
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(250))
            if await Task.detached(operation: { !Engine.snapshot().isRunning }).value { return }
        }
    }

    /// Brings the cellar up to date before Steam starts: refreshed for the installed engine, and with the
    /// display mode the settings ask for. Wine's own windows are kept off screen while it works.
    private func prepareCellar() async {
        let hider = Engine.keepHidden()
        defer { hider.cancel() }
        await Cellar.replaceOlderEngine()
        IconStore.nameSteam()
        Task.detached(priority: .utility) { _ = IconStore.refreshPrograms() }   // programs a game installed since
        if EngineKind.active == .iridium27 { await Task.detached { Cellar.replaceOlderIridium27() }.value }
        await Task.detached { Cellar.adoptUserName() }.value
        await Cellar.refreshForEngine()
        if EngineKind.active == .iridium27, !Cellar.hasIridium27Defaults { try? await WindowsSettings.applyIridium27Defaults() }
        let retina = drawsRetina
        if (try? String(contentsOf: Paths.displayMarker, encoding: .utf8)) != (retina ? "Y" : "N") {
            try? await WindowsSettings.applyDisplay(retina: retina)
        }
    }

    private func showSteam() {
        steamHider?.cancel()
        steamWasOpened = true
        Steam.letWindowsBe()   // before asking, so that Steam is free to come forward when it hears
        steamApps().forEach { $0.unhide() }
        // Steam leaves the Dock while it is hidden, and macOS won't unhide an app that isn't in the Dock on
        // another app's say-so. The engine listens for this and unhides Steam itself.
        DistributedNotificationCenter.default().postNotificationName(.init("PortShowSteam"), object: nil, userInfo: nil, deliverImmediately: true)
        bringSteamForward()
    }

    /// Puts Steam's window in front once it is there. Being let out of hiding isn't enough: the add-on turned down
    /// Steam's own wish to come forward while its windows were kept back, Steam doesn't ask twice, and macOS only lets
    /// the app in front, which is Port, hand that place over. Without this a question of Steam's sat behind Port's
    /// window with nothing but a new Dock icon to tell of it. Does nothing while the person is in another app.
    private func bringSteamForward() {
        steamRaiser?.cancel()
        steamRaiser = Task {
            let end = Date().addingTimeInterval(20)
            while !Task.isCancelled, Date() < end {
                if NSApp.isActive {
                    let ready = await Task.detached(priority: .userInitiated) {
                        Engine.snapshot(noOlderThan: 1).steam.filter { Engine.hasWindow([$0]) }
                    }.value
                    guard !Task.isCancelled else { return }
                    if NSApp.isActive, let app = Engine.apps().first(where: { ready.contains($0.processIdentifier) }) {
                        NSApp.yieldActivation(to: app)
                        app.activate(from: .current, options: .activateAllWindows)
                    }
                } else if steamApps().contains(where: \.isActive) {
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    /// While a game starts, Steam would otherwise flash its window; keep its apps hidden for a while. On Iridium 27
    /// the add-on keeps Steam's windows from showing at all meanwhile, and from bringing Steam back out of hiding.
    private func keepSteamHidden(for duration: Duration) {
        steamHider?.cancel()
        steamRaiser?.cancel()
        steamWasOpened = false
        Steam.holdWindowsBack()
        tendSteamWindows()
        steamHider = Task {
            // Hidden the moment Steam comes forward, not at the next look: a look every so often let its window be
            // seen for a moment. On Iridium 27 every program runs from the same loader, so Steam is told by its process.
            let center = NSWorkspace.shared.notificationCenter
            let names: [Notification.Name] = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification]
            let watchers = names.map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { note in
                    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                    let pid = app.processIdentifier
                    if app.localizedName == "Steam (Port)" || Engine.snapshot(noOlderThan: 0).steam.contains(pid) { app.hide() }
                }
            }
            defer { watchers.forEach(center.removeObserver) }
            let end = ContinuousClock.now + duration
            while !Task.isCancelled, ContinuousClock.now < end {
                steamApps().filter { !$0.isHidden }.forEach { $0.hide() }
                try? await Task.sleep(for: .milliseconds(250))
            }
            // Called off by another call, which wrote the file again, or by showSteam, which took it away. A Steam
            // that is only there for games stays out of sight after this too (`tendSteamWindows`).
            if !Task.isCancelled, !steamStaysBack { Steam.letWindowsBe() }
        }
    }

    /// Steam is there only for games and nobody has opened it, so its windows stay out of sight, as -silent kept them
    /// on Iridium 26: a Steam that is slow to start makes its main window long after the game is up. Questions Steam
    /// asks go through showSteam, which ends this until Steam is next hidden.
    private var steamStaysBack: Bool { steamIsOnlyForGames && engineIsRunning && !steamWasOpened }

    /// Renews the date of Steam's file while it stays back; the add-on lets go of one two minutes old.
    private func tendSteamWindows() {
        guard steamBackTender == nil else { return }
        steamBackTender = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if steamStaysBack { Steam.stillHoldWindowsBack() }
            }
        }
        // A click on Steam's Dock icon brings Steam forward, and the add-on says so.
        DistributedNotificationCenter.default().addObserver(forName: .init("PortSteamOpened"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.steamIsOnlyForGames = false; self.steamCameWithGame = false
                self.steamWasOpened = true
                self.steamHider?.cancel()
                Steam.letWindowsBe()
            }
        }
    }

    private func steamApps() -> [NSRunningApplication] {
        let steam = Set(Engine.snapshot(noOlderThan: 1).steam)
        return Engine.apps().filter { steam.contains($0.processIdentifier) }
    }
}
