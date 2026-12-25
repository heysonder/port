import SwiftUI

struct RootView: View {
    private var questionTitle: String {
        switch model.question {
        case .restart(let game, let open): "Close \(open.formatted(.list(type: .and))) to play \(game.name)?"
        case .stop(let open): "Stop Steam and close \(open.formatted(.list(type: .and)))?"
        case nil: ""
        }
    }

    private var questionMessage: String {
        switch model.question {
        case .restart(let game, _): "A setting changed since Steam started, so Steam has to be restarted before \(game.name) can start. Whatever is open is closed right away, without saving."
        case .stop: "It is closed right away, without saving. To let it save, quit it from inside the game first."
        case nil: ""
        }
    }

    private var questionButton: String {
        if case .restart = model.question { "Close and Play" } else { "Stop Steam" }
    }

    @Environment(AppModel.self) private var model
    /// Setup and uninstalling take the whole window, with nothing of the library around them.
    private var isBare: Bool { model.needsSetup || model.uninstall != nil || model.isLeavingIridium27 || model.isConsideringIridium27 }

    private var usesSidebar: Bool { model.settings.libraryStyle == .sidebar && !isBare }

    var body: some View {
        Group {
            if let flow = model.uninstall {
                UninstallView(flow: flow)
            } else if model.isLeavingIridium27 {
                IridiumFarewellView().transition(.opacity)
            } else if model.isConsideringIridium27 {
                IridiumSetupView().transition(.opacity)   // on Iridium 26, until the move is confirmed
            } else if model.needsSetup {
                SetupView().modifier(StagedSetup())
            } else if usesSidebar {
                SidebarLibrary()
            } else if model.isDiscovering {
                DiscoverView()
            } else if let game = model.viewedGame {
                GamePage(game: game, startsExpanded: model.showsMoreInfo)
            } else {
                LibraryView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bottomBar { if !usesSidebar, !isBare, !model.games.isEmpty || model.engineIsRunning || model.stores.hasLauncher { StatusBar() } }
        .overlay { if let panel = model.panel { PanelView(panel: panel).transition(.opacity) } }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(.white)
        .navigationTitle(isBare ? "" : "Port")
        .toolbar {
            if model.viewedGame != nil, !usesSidebar, !model.isDiscovering, model.panel == nil {
                ToolbarItem(placement: .navigation) {
                    Button { model.viewing = nil } label: { Label("Library", systemImage: "chevron.left") }
                        .help("Back to your games")
                        .keyboardShortcut(.cancelAction)
                }
            }
            if isBare { EmptyBar() }
            if !isBare {
                ToolbarItemGroup(placement: .primaryAction) {
                    if let update = model.updater.available {
                        Button { model.open(.update(update)) } label: { Label("Update Port", systemImage: "arrow.down.circle.fill") }
                            .help("Port \(update.version) is out")
                    }
                    if !usesSidebar {   // there it is at the top of the list
                        Button { model.isDiscovering.toggle() } label: { Label("Discover", systemImage: "plus") }
                            .help("Find a game to install")
                    }
                    Button { model.openSteam() } label: { Label("Open Steam", systemImage: "macwindow") }
                        .help("Open Steam")
                    SettingsLink { Label("Settings", systemImage: "gearshape") }
                        .help("Settings")
                }
            }
        }
        .onDisappear { model.windowClosed() }   // closed with its close button: see `windowClosed`
        .task {
            ScrollAxis.start()
            ScrollGlide.isOn = model.settings.smoothScrolling
            model.settings.appIcon.apply()   // the Dock forgets a chosen icon between launches
            while !Task.isCancelled {
                await model.refresh()
                // Each look lists every process on the Mac and reads Steam's records. Often while something is
                // starting or Port is in front; seldom when nothing is running at all; and while a game is being
                // played with Port behind it, once a minute: macOS tells Port the moment the game ends.
                let pause = model.isBusy ? 1 : NSApp.isActive ? 3 : model.isOnlyPlaying ? 60 : model.engineIsRunning ? 6 : 15
                try? await Task.sleep(for: .seconds(pause))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }   // so coming back to Port never shows a stale window
        }
        .task(id: model.settings.checksForUpdates) {
            while model.settings.checksForUpdates, !Task.isCancelled {
                await model.updater.check()
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
        .onOpenURL { model.open($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.portWillQuit() }
        .confirmationDialog(questionTitle, isPresented: Binding(get: { model.question != nil }, set: { if !$0 { model.question = nil } })) {
            Button(questionButton, role: .destructive) { model.confirm() }
            Button("Cancel", role: .cancel) { model.question = nil }
        } message: {
            Text(questionMessage)
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
            if let game = model.failedToStart { Button("Write a Report…") { model.open(.report(game, .start)) } }
        } message: {
            Text(model.error ?? "")
        }
    }
}

/// A window with nothing in its toolbar gets the short title bar and tight corners of older Macs. This takes up the
/// place of a button without showing one.
private struct EmptyBar: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 28, height: 28).accessibilityHidden(true) }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 28, height: 28).accessibilityHidden(true) }
        }
    }
}

/// What is running, as a pill that floats at the bottom of the window or the sidebar.
struct StatusBar: View {
    @Environment(AppModel.self) private var model

    private var status: String {
        for game in model.games {
            switch model.states[game.id] {
            // What is being waited for, when that isn't the game itself: Steam, or an update of the game.
            case .starting(let message): return message.contains("Steam") || message.hasPrefix("Updating") ? message : "Starting \(game.name)"
            case .playing: return "Playing \(game.name)"
            case .quitting: return "Quitting \(game.name)"
            case .stuck: return "\(game.name) is stuck"
            case nil: continue
            }
        }
        if model.steamIsInBackground { return "Steam ready" }
        if model.steamIsRunning { return "Steam running" }
        if model.engineIsRunning { return "Engine running" }
        return "Idle"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.offersEngineUpdate { EngineUpdateButton().transition(.opacity) }
            ForEach(model.stores.connected.filter { $0.program != nil && $0.account != nil }, id: \.kind) { LauncherPill(store: $0) }
            running
        }
        .animation(.easeOut(duration: 0.25), value: model.offersEngineUpdate)
        .padding(.horizontal, 14)
        .padding(.bottom, 12).padding(.top, 6)
    }

    private var running: some View {
        HStack(spacing: 8) {
            // What's running, as a floating pill instead of a full-width strip.
            HStack(spacing: 7) {
                Circle()
                    .fill(model.engineIsRunning ? AnyShapeStyle(Theme.live) : AnyShapeStyle(Color.white.opacity(0.28)))
                    .frame(width: 6, height: 6)
                Text(status)
                    .foregroundStyle(.white.opacity(model.engineIsRunning ? 0.85 : 0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if model.engineIsRunning {
                    Button { model.askToStop() } label: {
                        Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 2).padding(.trailing, -7)   // as far from the pill's end as from its top and bottom
                    .help("Stop Port's Steam and every game")
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .pill()
            .help("Port has its own copy of Steam for Windows, separate from Steam for Mac. It starts and stops with Port.")
            Spacer(minLength: 0)
        }
    }
}

/// Whether a store's own launcher is running, over the status pill. A click opens its window.
private struct LauncherPill: View {
    @Environment(AppModel.self) private var model
    let store: any GameStore

    var body: some View {
        let title = store.kind.title, isRunning = model.runningLaunchers.contains(store.kind)
        let isPlaying = model.states.keys.contains { StoreKind(of: $0) == store.kind }
        HStack(spacing: 7) {
            Button { model.openLauncher(of: store) } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(isRunning ? AnyShapeStyle(Theme.live) : AnyShapeStyle(Color.white.opacity(0.28)))
                        .frame(width: 6, height: 6)
                    Text("\(title) is \(isRunning ? "ready" : "stopped")").foregroundStyle(.white.opacity(isRunning ? 0.85 : 0.55)).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(title)")
            if isRunning {
                Button { model.stopLauncher(of: store) } label: {
                    Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isPlaying)
                .padding(.leading, 2).padding(.trailing, -7)
                .help(isPlaying ? "Quit your game first" : "Stop \(title), and what it is downloading")
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .padding(.horizontal, 11)
        .frame(height: 26)
        .pill()
    }
}

/// A newer engine has been downloaded, and Steam still runs on the old one. Sits over the status pill.
private struct EngineUpdateButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isWorking = model.isFinishingEngineUpdate
        Button { model.finishEngineUpdate() } label: {
            HStack(spacing: 7) {
                Group {
                    if isWorking { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold)) }
                }
                .frame(width: 12)
                Text(isWorking ? "Updating Iridium…" : "Restart Steam to update").lineLimit(1)
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 11)
            .frame(height: 26)   // the status pill's
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .pill()
        .help(model.waitingEngine.map { "Iridium \($0) is ready. Restarting Steam takes a moment, and downloads carry on afterwards." } ?? "")
    }
}

private extension View {
    /// Glass where the system has it, a soft raised fill before.
    @ViewBuilder
    func pill() -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(Theme.raised, in: Capsule())
        }
    }
}

extension View {
    /// Floats a bar over the bottom of the window. The content scrolls under it, with nothing drawn behind it.
    @ViewBuilder
    func bottomBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(macOS 26.0, *) {
            safeAreaInset(edge: .bottom, spacing: 0) { bar() }
                .scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) { bar() }
        }
    }
}
