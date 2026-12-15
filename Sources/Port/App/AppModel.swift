import AppKit
import Observation

/// The app's state: setup, the installed games, what is running, and the actions the window offers.
@MainActor @Observable
final class AppModel {
    /// What a game is doing, shown on its poster and in the status bar.
    enum GameState: Equatable {
        case starting(String)
        case playing
    }

    let setup = SetupModel()
    private(set) var games: [Game] = []
    private(set) var states: [Int: GameState] = [:]
    private(set) var steamIsRunning = false
    private(set) var engineIsRunning = false
    var settings = Settings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if settings.motionBlur != oldValue.motionBlur { settings.motionBlur.tellEngine() }
            if settings.appIcon != oldValue.appIcon { settings.appIcon.apply() }
        }
    }
    var error: String?
    /// The settings popover; the toolbar button and ⌘, both open it.
    var isShowingSettings = false
    let isDemo: Bool

    private let discord = DiscordPresence()
    /// The game Discord is currently showing, so the status is only sent when it changes.
    private var gameOnDiscord: Int?
    private var didTidy = false
    /// Steam was started only to run a game, as opposed to being opened by hand.
    private var steamIsOnlyForGames = false
    private var idleSince: Date?
    private var launchStarted: [Int: Date] = [:]
    /// How far a launch has got. It only ever moves forward, so the status never seems to go back a step
    /// while Steam comes up or the game hands over from its own launcher.
    private enum LaunchStep: Int { case steam, game, loading }
    private var launchStep: [Int: LaunchStep] = [:]
    /// Games whose launch had to restart Steam first, so the status says so.
    private var restartsSteam: Set<Int> = []
    /// True while the old Steam is on its way out, when its last processes shouldn't count as Steam being up.
    private var steamIsStopping = false
    private var firstSeen: [Int: Date] = [:]
    private var windowSeen: Set<Int> = []
    private var steamHider: Task<Void, Never>?

    /// - Parameter demo: sample games, for rendering the window without a real library.
    init(demo: [Game]? = nil) {
        isDemo = demo != nil
        games = demo ?? []
        if let demo, demo.count > 1 {
            states[demo[0].id] = .starting("Launching…")
            states[demo[1].id] = .playing
        }
    }

    var needsSetup: Bool { !isDemo && !setup.isComplete }
    /// True while something is starting, so the window checks more often.
    var isBusy: Bool { !launchStarted.isEmpty }

    // MARK: Keeping up with what is on disk and what is running

    func refresh() async {
        guard !isDemo else { return }
        setup.refresh()
        guard setup.isComplete else { return }
        let (found, snapshot) = await Task.detached(priority: .utility) { (Library.scan(), Engine.snapshot()) }.value
        if found != games { games = found }
        if engineIsRunning != snapshot.isRunning || !didTidy {   // tidy the cellar at launch and after each session
            if !snapshot.isRunning { Cellar.tidy() }
            didTidy = true
        }
        engineIsRunning = snapshot.isRunning
        steamIsRunning = !snapshot.steam.isEmpty
        serverPid = snapshot.server
        if awaitingSession, let pid = snapshot.server {   // the first look after starting Steam records which session is ours
            session.server = Int(pid)
            awaitingSession = false
        }
        updateStates(snapshot)
        updateDiscord()
        stopSteamIfIdle()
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
        let step = max(launchStep[id]?.rawValue ?? 0, step.rawValue)
        launchStep[id] = LaunchStep(rawValue: step)
        switch launchStep[id] {
        case .loading: return .starting("Loading…")
        case .game: return .starting("Launching…")
        default: return .starting(restartsSteam.contains(id) ? "Restarting Steam…" : "Starting Steam…")
        }
    }

    /// Works out each game's state from its processes. It never ends a game; only `quit` does that.
    private func updateStates(_ snapshot: Engine.Snapshot) {
        let steamIsUp = !snapshot.steam.isEmpty && !steamIsStopping
        let windowed = Set(Engine.apps().filter { $0.activationPolicy == .regular }.map(\.processIdentifier))
        let now = Date()
        for game in games {
            let id = game.id
            let processes = snapshot.processes(of: game)
            guard !processes.isEmpty else {
                firstSeen[id] = nil
                windowSeen.remove(id)
                guard let started = launchStarted[id] else { states[id] = nil; continue }
                if game.isUpdating {
                    // Steam updates a game before it will start it. That can take a while, so say so and keep waiting.
                    launchStarted[id] = now
                    let percent = game.downloadFraction.map { $0 > 0 ? " \(Int($0 * 100))%" : "" } ?? ""
                    states[id] = .starting("Updating\(percent)…")
                } else if now.timeIntervalSince(started) > 120 {
                    launchStarted[id] = nil
                    states[id] = nil
                    error = "\(game.name) didn't start. Open Steam to see what it needs."
                } else {
                    states[id] = starting(id, at: steamIsUp ? .game : .steam)
                }
                continue
            }

            if firstSeen[id] == nil { firstSeen[id] = now }
            if processes.contains(where: windowed.contains) {
                windowSeen.insert(id)
                launchStarted[id] = nil
                states[id] = .playing
            } else if windowSeen.contains(id) || now.timeIntervalSince(firstSeen[id] ?? now) > 45 {
                // Running with no visible window: tabbed away, on another Space, or minimized.
                launchStarted[id] = nil
                states[id] = .playing
            } else {
                // Still coming up. Count the wait from now, in case a launcher exits before the game appears.
                if launchStarted[id] != nil { launchStarted[id] = now }
                states[id] = starting(id, at: .loading)
            }
        }
    }

    /// With "Keep Steam in the background" on, Steam is only there to run games. Once the last game has been
    /// closed for a little while (long enough for Steam to sync saves), stop it, unless it was opened by hand
    /// or is still downloading something.
    private func stopSteamIfIdle() {
        let busy = !states.isEmpty || games.contains { $0.isUpdating || !$0.isInstalled }
        guard settings.keepSteamInBackground, steamIsOnlyForGames, engineIsRunning, !busy else { idleSince = nil; return }
        if let idleSince {
            if Date().timeIntervalSince(idleSince) > 30 { stop() }
        } else {
            idleSince = Date()
        }
    }

    // MARK: Actions

    func play(_ game: Game) {
        if states[game.id] == .playing {   // already running: bring it forward instead of starting a second copy
            let processes = Set(Engine.snapshot().processes(of: game))
            Engine.apps().filter { processes.contains($0.processIdentifier) }.forEach { $0.activate() }
            return
        }
        guard launchStarted[game.id] == nil else { return }
        launchStarted[game.id] = Date()
        launchStep[game.id] = nil
        // Settings reach games through Steam's environment, so a Steam that Port didn't start with the
        // current ones has to be restarted first.
        let restart = engineIsRunning && !sessionIsCurrent
        if restart { restartsSteam.insert(game.id) } else { restartsSteam.remove(game.id) }
        states[game.id] = starting(game.id, at: steamIsRunning && !restart ? .game : .steam)
        let quiet = settings.keepSteamInBackground && Steam.hasSignedIn
        Task {
            if restart { await stopAndWait(keeping: game.id) }
            if !engineIsRunning { steamIsOnlyForGames = quiet }   // this launch is what starts Steam
            await runSteam((quiet ? ["-silent"] : []) + ["-applaunch", String(game.id)] + game.launchArguments)
            if quiet { keepSteamHidden(for: .seconds(40)) }
        }
    }

    /// Ends a running game outright, for when it has frozen or Cmd+Q doesn't reach it.
    func quit(_ game: Game) {
        Engine.snapshot().processes(of: game).forEach { kill($0, SIGKILL) }
        launchStarted[game.id] = nil
        states[game.id] = nil
    }

    /// Brings Steam's window up, starting Steam if needed.
    func openSteam() {
        steamIsOnlyForGames = false
        showSteam()
        Task { await runSteam(["steam://open/main"]) }
    }

    /// Asks Steam to install an app; Steam shows its own confirmation.
    func install(_ id: Int) {
        steamIsOnlyForGames = false
        showSteam()
        Task { await runSteam(["steam://install/\(id)"]) }
    }

    /// Deletes a game's files. Steam keeps its own record of what is installed, so it is stopped first.
    func delete(_ game: Game) {
        guard states[game.id] == nil else { error = "Quit \(game.name) before deleting it."; return }
        guard states.isEmpty else { error = "Quit the game that's running before deleting another."; return }
        Task {
            if engineIsRunning { await stopAndWait() }
            do {
                try Cellar.delete(game)
                games.removeAll { $0.id == game.id }
            } catch {
                self.error = "Couldn't delete \(game.name): \(error.localizedDescription)"
            }
        }
    }

    /// Stops Steam and every game.
    func stop() {
        steamIsOnlyForGames = false
        idleSince = nil
        launchStarted.removeAll()
        states.removeAll()
        Engine.stopEverything()
        steamIsRunning = false
        engineIsRunning = false
    }

    /// Takes effect the next time Steam starts, which is when the cellar is updated to match.
    func setRetina(_ on: Bool) {
        settings.retina = on
        Task { if engineIsRunning { await stopAndWait() } }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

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
        /// The session was started by a Port that can change motion blur and log frame times while games run.
        var liveSettings: Bool {
            get { UserDefaults.standard.bool(forKey: "session.liveSettings") }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "session.liveSettings") }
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
            && session.retina == drawsRetina
    }

    /// Retina drawing is used only on a Retina display. On an ordinary one it would draw everything at twice
    /// the size, so Port leaves it off there whatever the setting says, and picks it up again when the main
    /// display changes (at the next Play, since it takes a Steam restart).
    private var drawsRetina: Bool {
        settings.retina && (NSScreen.screens.first?.backingScaleFactor ?? 1) > 1
    }

    private func runSteam(_ arguments: [String]) async {
        let newSession = !engineIsRunning
        if newSession {
            await prepareCellar()
            session.frameRateCounter = settings.frameRateCounter
            session.liveSettings = true
            settings.motionBlur.tellEngine()
            session.retina = drawsRetina
            awaitingSession = true
        }
        do {
            try Steam.run(arguments, frameRateCounter: settings.frameRateCounter, newSession: newSession)
            steamIsRunning = true
            engineIsRunning = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// - Parameter launch: a game being launched, whose launch carries on once Steam has stopped.
    private func stopAndWait(keeping launch: Int? = nil) async {
        stop()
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
        await Cellar.refreshForEngine()
        let retina = drawsRetina
        if (try? String(contentsOf: Paths.displayMarker, encoding: .utf8)) != (retina ? "Y" : "N") {
            try? await WindowsSettings.applyDisplay(retina: retina)
        }
    }

    private func showSteam() {
        steamHider?.cancel()
        steamApps().forEach { $0.unhide() }
        // Steam leaves the Dock while it is hidden, and macOS won't unhide an app that isn't in the Dock on
        // another app's say-so. The engine listens for this and unhides Steam itself.
        DistributedNotificationCenter.default().postNotificationName(.init("PortShowSteam"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// While a game starts, Steam would otherwise flash its window; keep its apps hidden for a while.
    private func keepSteamHidden(for duration: Duration) {
        steamHider?.cancel()
        steamHider = Task {
            let end = ContinuousClock.now + duration
            while !Task.isCancelled, ContinuousClock.now < end {
                steamApps().filter { !$0.isHidden }.forEach { $0.hide() }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    private func steamApps() -> [NSRunningApplication] {
        let steam = Set(Engine.snapshot().steam)
        return Engine.apps().filter { steam.contains($0.processIdentifier) }
    }
}
