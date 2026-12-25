import SwiftUI

/// Setting Battle.net up: fetches and runs Blizzard's installer, then opens Battle.net, where the person signs in.
struct BattleNetSignIn: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void
    @State private var stage = Stage.asking
    @State private var work: Task<Void, Never>?
    @State private var browser = BattleNetLinks.Choice.usual
    @State private var isInBrowser = false
    /// The page should have been there by now.
    @State private var isStuck = false

    private enum Stage: Equatable { case asking, fetching, installing, opening, open, failed(String) }

    var body: some View {
        VStack(spacing: 16) {
            switch stage {
            case .asking:
                words(BattleNetProgram.isHere ? "Battle.net is already installed. Port opens it so you can sign in."
                      : "Port downloads Battle.net from Blizzard and installs it. Then it opens so you can sign in.")
                Button(BattleNetProgram.isHere ? "Open Battle.net" : "Install Battle.net", action: begin).buttonStyle(SolidButton())
            case .fetching: busy("Downloading Battle.net…")
            case .installing: busy("Installing. Blizzard's window shows the progress.")
            case .opening: busy("Opening Battle.net…")
            case .open:
                busy("Waiting for you to sign in in the Battle.net window…")
                switch browser {
                case .usual: EmptyView()
                case .other(_, let name):
                    if isInBrowser { hint("If \(name) asks whether Blizzard's page may reach this Mac, click Allow. Nothing happens after that? Click Cancel in the Battle.net window and try once more.") }
                    else { hint("Signing in with Google or another account opens in \(name), as Safari can't finish it.") }
                case .none:
                    hint(isInBrowser ? "Safari can't pass that sign-in back to Battle.net. Click Cancel in its window, then use your email and password."
                         : "Use your email and password there. Signing in with Google or another account can't finish in Safari.")
                }
                if isStuck { Button("Restart Battle.net", action: startAgain).buttonStyle(QuietButton()) }
            case .failed(let problem):
                words(problem)
                Button("Try Again", action: begin).buttonStyle(QuietButton())
            }
        }
        .padding(.horizontal, 28)
        .onDisappear { work?.cancel() }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380)
    }

    private func busy(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    /// Now and then the sign-in page never finishes loading on Iridium 27. Opening it again would only bring the same
    /// window forward, so that one is ended first.
    private func startAgain() {
        work?.cancel()
        stage = .opening
        Task {
            await Task.detached { BattleNetProgram.processes.stop() }.value
            begin()
        }
    }

    private func begin() {
        work?.cancel()
        work = Task {
            do {
                if !BattleNetProgram.isHere {
                    stage = .fetching
                    let setup = try await BattleNetProgram.fetch()
                    try Task.checkCancellation()
                    stage = .installing
                    try await model.run(setup)
                    try await BattleNetProgram.finishInstalling()
                }
                try Task.checkCancellation()
                stage = .opening
                (browser, isInBrowser, isStuck) = (BattleNetLinks.choice, false, false)
                for again in (0..<3).reversed() {
                    let old = await Task.detached {
                        // The log of one that is running already is this time's.
                        let logs = BattleNetProgress.logs()
                        return Set(BattleNetProgram.processes.isRunning(in: Engine.snapshot()) ? logs.dropLast() : logs[...])
                    }.value
                    try await model.run(BattleNetProgram.opening(), raising: BattleNetProgram.processes)
                    stage = .open
                    if try await waitForSignIn(besides: old, givesUp: again > 0) { return done() }
                    stage = .opening
                    await Task.detached { BattleNetProgram.processes.stop() }.value
                    try Task.checkCancellation()
                }
            } catch is CancellationError {
            } catch { stage = .failed(error.localizedDescription) }
        }
    }

    /// Until Battle.net's log says that someone is signed in, which one that kept its login is by itself.
    /// - Parameter givesUp: whether to come back with false when the first page gets stuck, so that Battle.net can be
    ///   opened again. The page loads in about four seconds, or never: on an Iridium 27 without patch 0144 it often froze.
    private func waitForSignIn(besides old: Set<URL>, givesUp: Bool) async throws -> Bool {
        var hasBeenThere = false
        let opened = ContinuousClock.now
        var begun: ContinuousClock.Instant?, accepted: ContinuousClock.Instant?, lastSeen: ContinuousClock.Instant?
        while true {
            try await Task.sleep(for: .seconds(2))
            let (progress, isRunning) = await Task.detached {
                (BattleNetProgress.now(besides: old), BattleNetProgram.processes.isRunning(in: Engine.snapshot()))
            }.value
            try Task.checkCancellation()
            let now = ContinuousClock.now
            if progress.isSignedIn { return true }
            // It was let in and nothing went wrong since: good enough, should the last message ever read differently.
            accepted = progress.isAccepted ? accepted ?? now : nil
            if let accepted, now - accepted > .seconds(20), isRunning { return true }
            isInBrowser = progress.isInBrowser
            begun = progress.hasBegun && !progress.hasLoaded ? begun ?? now : nil
            hasBeenThere = hasBeenThere || progress.hasLoaded
            if givesUp, !hasBeenThere, let begun, now - begun > .seconds(14) { return false }
            // Now and then it stops before it asks for the page at all. An update of its own keeps its log going.
            if givesUp, !progress.hasBegun, isRunning, progress.silence > 30 { return false }
            isStuck = begun.map { now - $0 > .seconds(20) } ?? (!progress.hasBegun && now - opened > .seconds(60))
            // It may start itself again, after an update.
            if isRunning { lastSeen = now }
            if let lastSeen, now - lastSeen > .seconds(20) { throw BattleNetProblem.closed }
        }
    }
}
