import Foundation

/// `Port --battlenet <what> [file]`: tries the parts that need neither an account nor the launcher. `products` reads a
/// product.db; `library` lists the games of the cellar in PORT_HOME, with what each is started with; `config` shows
/// what becomes of a Battle.net.config; `progress` reads how far signing in got from a log; `processes` reads commands, one to a line; `fetch` downloads the installer and
/// looks at it, without running it. `install`, `open`, `status` and `stop` do what Connect and the launcher's buttons do,
/// with the real thing; PORT_CHECK_DEBUG is then what Wine writes to battlenet.log.
enum BattleNetCheck {
    static func run(_ arguments: [String]) async {
        let data = arguments.dropFirst().first.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
        switch arguments.first {
        case "products":
            guard let found = data.flatMap(BattleNetLibrary.read) else { return print("not a record") }
            for one in found { print(one.uid, one.code, one.name, one.product?.launch ?? "-", one.path, one.isInstalled, one.isPlayable, one.version, one.toDownload, one.remaining, BattleNetProduct.cantRun(one.name), separator: " | ") }
        case "library":
            for game in BattleNetLibrary.games() {
                let launch = BattleNetLibrary.install(game.id).map { one in Result { try BattleNetProgram.launch(one) } }
                print(game.id, game.store, game.name, game.folder.path, game.sizeOnDisk, game.downloadStatus ?? "installed", game.windowsFolders.first ?? "-", separator: " | ")
                if case .success(let launch)? = launch { print("   ", StoreLaunch.windowsPath(launch.program.path), launch.arguments(adding: ["-port"])) } else { print("    no launch") }
            }
        case "config": print(BattleNetProgram.prepared(data).map { String(decoding: $0, as: UTF8.self) } ?? "left alone")
        case "links": print(await BattleNetLinks.choice, await BattleNetLinks.environment())
        case "progress": print(BattleNetProgress(String(decoding: data ?? Data(), as: UTF8.self)))
        case "processes":
            var snapshot = Engine.Snapshot()
            snapshot.programs = String(decoding: data ?? Data(), as: UTF8.self).split(separator: "\n").enumerated().map { (Int32($0.offset), String($0.element)) }
            let program = BattleNetProgram.processes
            print("its own:", program.processes(in: snapshot), "running:", program.isRunning(in: snapshot), "ready:", program.isReady(in: snapshot), "installing:", BattleNetProgram.isInstalling(snapshot))
        case "fetch":
            guard ProcessInfo.processInfo.environment["PORT_HOME"] != nil else { return print("Set PORT_HOME to rehearse this.") }
            do {
                let setup = try await BattleNetProgram.fetch()
                print(StoreLaunch.windowsPath(setup.program.path), setup.arguments(adding: []))
                try? FileManager.default.removeItem(at: setup.program)
            } catch { print("failed:", error.localizedDescription) }
        case "install", "open":
            guard Paths.isApart else { return print("Set PORT_HOME to rehearse this.") }
            do {
                if arguments[0] == "install" {
                    try start(try await BattleNetProgram.fetch())
                    print("installer started")
                    try await BattleNetProgram.finishInstalling()
                    print("installed")
                }
                try start(try await BattleNetProgram.opening())
                for second in 1...90 {
                    try await Task.sleep(for: .seconds(1))
                    if BattleNetProgram.processes.isReady(in: Engine.snapshot()) { return print("ready after \(second) s") }
                }
                print("not ready after 90 s")
            } catch { print("failed:", error.localizedDescription) }
        case "status":
            let snapshot = Engine.snapshot()
            snapshot.programs.forEach { print($0.pid, $0.command.prefix(260)) }
            print("running:", BattleNetProgram.processes.isRunning(in: snapshot), "ready:", BattleNetProgram.processes.isReady(in: snapshot))
        case "stop":
            guard Paths.isApart else { return print("Set PORT_HOME to rehearse this.") }
            BattleNetProgram.stop()
        default: print("products, library, config, progress, links, processes, fetch, install, open, status or stop")
        }
    }

    private static func start(_ launch: StoreLaunch) throws {
        var extra = launch.environment
        extra["WINEDEBUG"] = ProcessInfo.processInfo.environment["PORT_CHECK_DEBUG"]
        _ = try Engine.start(StoreLaunch.windowsPath(launch.program.path), launch.arguments(adding: []), in: launch.directory, extra: extra,
                             overrides: launch.overrides, log: launch.log, frameRateCounter: false, recordsFreezes: false,
                             fullScreen: .belowNotch, renderScale: 1, session: "check")
    }
}
