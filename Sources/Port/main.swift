import SwiftUI

struct PortApp: App {
    @State private var model: AppModel

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        DownloadNotice.shared.start { game in if model.games.contains(where: { $0.id == game }) { model.viewing = game } }
    }

    var body: some Scene {
        Window("Port", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 560)
                .preferredColorScheme(.dark)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task {
                        await model.updater.check()
                        if let update = model.updater.available { model.open(.update(update)) } else { model.updater.tellLastCheck() }
                    }
                }
                .disabled(model.updater.isChecking)
            }
        }

        SwiftUI.Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

// A copy made to be tried beside the real Port (scripts/try-launchers.sh) says in its Info.plist where its own folder is,
// so that it never opens the real one, however it is started. First of all, before anything asks for a path.
if let own = Bundle.main.object(forInfoDictionaryKey: "PortEnvironment") as? [String: String] {
    own.forEach { setenv($0.key, NSString(string: $0.value).expandingTildeInPath, 0) }
}

// Developer entry points; a normal launch falls through to the app.
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--uninstall"), index + 1 < arguments.count {
    // `Port --uninstall list|keep|all`: what uninstalling would remove, or does it. Deleting needs PORT_HOME, so that
    // this can only ever be rehearsed on a folder made for it.
    let keeps = arguments[index + 1] != "all"
    print("layout: \(Paths.installedEngine.lastPathComponent)")
    Uninstall.steps(keepingGames: keeps).forEach { step in print(step.title); step.places.forEach { print("   \($0.path)") } }
    if arguments[index + 1] != "list" {
        guard ProcessInfo.processInfo.environment["PORT_HOME"] != nil else { print("Set PORT_HOME to rehearse a deletion."); exit(1) }
        nonisolated(unsafe) var isDone = false
        Task.detached { let left = await Uninstall.run(keepingGames: keeps) { step, fraction in print("\(Int(fraction * 100))% \(step)") }; print("left: \(left.map(\.path))"); isDone = true }
        while !isDone { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    exit(0)
}
if arguments.contains("--steam-door") {   // says what Port hears through Steam's door: the launches waiting for an answer
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        let waiting = await SteamDoor.waiting()
        let times = Steam.saveTimes(of: 1422450)
        print("Steam answers: \(await SteamDoor.isOpen())")
        print("waiting: \(waiting)\nsave times of 1422450: \(String(describing: times.mac)), \(String(describing: times.cloud))")
        done.signal()
    }
    done.wait()
    exit(0)
}
if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    let game = arguments.firstIndex(of: "--game").flatMap { $0 + 1 < arguments.count ? Int(arguments[$0 + 1]) : nil }
    MainActor.assumeIsolated { Snapshot.render(to: arguments[index + 1], demo: arguments.contains("--demo"), install: arguments.contains("--install"),
                    preview: arguments.firstIndex(of: "--preview").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }, game: game, more: arguments.contains("--more"),
                    settings: arguments.firstIndex(of: "--settings").flatMap { arguments.indices.contains($0 + 1) ? SettingsView.Pane(rawValue: arguments[$0 + 1]) : nil },
                    post: arguments.firstIndex(of: "--post").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }) }
    exit(0)
}
if let index = arguments.firstIndex(of: "--agreements"), index + 1 < arguments.count, let app = Int(arguments[index + 1]) {
    // What a game asks to be accepted, and which of it still is; with a file after it, accepts them in that copy of Steam's settings.
    print("all:", Agreements.all(for: app).map { "\($0.id) v\($0.version) \($0.name) \($0.page?.absoluteString ?? "-")" })
    print("pending:", Agreements.pending(for: app).map(\.id))
    if index + 2 < arguments.count {
        do { try Agreements.accept(Agreements.all(for: app), for: app, in: URL(fileURLWithPath: arguments[index + 2])); print("written") } catch { print("failed:", error) }
    }
    exit(0)
}
// A game's mods, in any copy of its folder: --mods <app id> <folder> [add <file> | get <GameBanana link> | on <mod> | off <mod> | remove <mod> | rename <mod> <name> | mend]
if let index = arguments.firstIndex(of: "--mods"), index + 2 < arguments.count, let rules = Int(arguments[index + 1]).flatMap(ModGames.rules) {
    let folder = URL(fileURLWithPath: arguments[index + 2], isDirectory: true)
    let action = arguments.dropFirst(index + 3).first, subject = arguments.dropFirst(index + 4).first
    let mod = rules.mods(in: folder).first { $0.id == subject }
    do {
        switch (action, subject, mod) {
        case ("add", let file?, _): try rules.add(URL(fileURLWithPath: file), named: nil, to: folder)
        case ("get", let text?, _):
            guard let link = URL(string: text).flatMap(ModLink.init) else { print("failed: not a link Port takes"); exit(1) }
            nonisolated(unsafe) var result: Result<GameBanana.Download, Error>?
            Task.detached { do { result = .success(try await GameBanana.fetch(link) { _ in }) } catch { result = .failure(error) } }
            while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            let download = try result!.get()
            defer { download.cleanUp() }
            print("got \(download.file.lastPathComponent), called \(download.name ?? "-")")
            try rules.add(download.file, named: download.name, to: folder)
        case ("on", _, let mod?): try rules.turn(mod, on: true, in: folder)
        case ("off", _, let mod?): try rules.turn(mod, on: false, in: folder)
        case ("remove", _, let mod?): try rules.remove(mod, from: folder)
        case ("rename", _, let mod?):
            let name = Mods.tidy(arguments.dropFirst(index + 5).first ?? "")
            guard !name.isEmpty else { print("failed: no name"); exit(1) }
            try rules.rename(mod, to: name, in: folder)
        case ("mend", _, _): try rules.mend(folder)
        case (nil, _, _): break
        default: print("No such mod, or nothing Port knows how to do."); exit(1)
        }
    } catch { print("failed: \(error.localizedDescription)"); exit(1) }
    rules.mods(in: folder).forEach { print("\($0.id)\t\($0.isOn ? "on" : "off")\t\($0.size)\t\($0.name)\($0.detail.map { "\t(\($0))" } ?? "")") }
    exit(0)
}
// The report about a game that didn't work, as its player would see it: --report <app id> <problem> [note]
if let index = arguments.firstIndex(of: "--report"), index + 2 < arguments.count, let app = Int(arguments[index + 1]),
   let problem = ProblemReport.Problem(rawValue: arguments[index + 2]) {
    let game = Library.scan().first { $0.id == app } ?? .notInstalled(app, "Game")
    print(ProblemReport(game: game, problem: problem, note: arguments.dropFirst(index + 3).first ?? "", speed: PlayReport.load(for: app)).text)
    exit(0)
}
// Iridium 27's follow-ups, for rehearsing them with PORT_HOME: --iridium backup-size | remove-backup | remove-27
if let index = arguments.firstIndex(of: "--iridium"), index + 1 < arguments.count {
    switch arguments[index + 1] {
    case "backup-size": print(ByteCountFormatter.string(fromByteCount: AppModel.iridium26BackupSize(), countStyle: .file))
    case "remove-backup": EngineKind.active = .iridium27; if !EngineKind.iridium26.isRunning() { AppModel.deleteFolders(of: .iridium26) }
    case "remove-27": EngineKind.active = .iridium26; if !EngineKind.iridium27.isRunning() { AppModel.deleteFolders(of: .iridium27) }
    default: break
    }
    exit(0)
}
if arguments.contains("--finish-engine-update") {   // starts Steam, waits for a newer engine to be there, and does what Restart Steam does
    guard ProcessInfo.processInfo.environment["PORT_HOME"] != nil else { print("Set PORT_HOME to rehearse this."); exit(1) }
    MainActor.assumeIsolated { _ = NSApplication.shared.setActivationPolicy(.accessory) }   // there is no window, and no Dock icon
    Task { @MainActor in
        func version() -> String { ((try? String(contentsOf: Paths.iridium27Engine.appendingPathComponent("version.txt"), encoding: .utf8)) ?? "none").trimmingCharacters(in: .whitespacesAndNewlines) }
        let model = AppModel()
        model.openSteam()
        for _ in 0..<120 where !model.offersEngineUpdate { try? await Task.sleep(for: .seconds(1)); await model.refresh() }
        print("on \(version()), waiting: \(model.waitingEngine ?? "none"), Steam up: \(model.steamIsRunning)")
        model.finishEngineUpdate()
        while model.isFinishingEngineUpdate { try? await Task.sleep(for: .milliseconds(250)) }
        try? await Task.sleep(for: .seconds(8))
        await model.refresh()
        print("on \(version()), waiting: \(model.waitingEngine ?? "none"), Steam up: \(model.steamIsRunning), offered: \(model.offersEngineUpdate)")
        model.stop()
        try? await Task.sleep(for: .seconds(3))
        exit(0)
    }
    RunLoop.main.run()
}
if let index = arguments.firstIndex(of: "--epic") {   // the parts of Epic Games that can be tried without an account
    let done = DispatchSemaphore(value: 0)
    Task.detached { await EpicCheck.run(Array(arguments.dropFirst(index + 1))); done.signal() }
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    exit(0)
}
if let index = arguments.firstIndex(of: "--battlenet") {   // the parts of Battle.net that can be tried without it
    let done = DispatchSemaphore(value: 0)
    Task.detached { await BattleNetCheck.run(Array(arguments.dropFirst(index + 1))); done.signal() }
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    exit(0)
}
if arguments.contains("--setup") {
    exit(MainActor.assumeIsolated { SetupRehearsal.run() })
}
if arguments.contains("--update") {   // what Update and Reopen does, for rehearsing a release; see scripts/release.sh
    let updater = MainActor.assumeIsolated { Updater() }
    Task { @MainActor in
        await updater.check()
        print(updater.lastCheck ?? "")
        if let update = updater.available { await updater.install(update) }
        if case .failed(let problem) = updater.stage { print(problem) }
        exit(updater.stage == .idle ? 0 : 1)   // a finished install has already quit
    }
    RunLoop.main.run()
}
Installer.ejectDiskImage()
PortApp.main()
