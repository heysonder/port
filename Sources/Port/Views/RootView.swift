import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// Setup and uninstalling take the whole window, with nothing of the library around them.
    private var isBare: Bool { model.needsSetup || model.uninstall != nil }

    private var usesSidebar: Bool { model.settings.libraryStyle == .sidebar && !isBare }

    var body: some View {
        Group {
            if let flow = model.uninstall {
                UninstallView(flow: flow)
            } else if model.needsSetup {
                SetupView()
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
        .bottomBar { if !usesSidebar, !isBare, !model.games.isEmpty || model.engineIsRunning { StatusBar() } }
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
        .task {
            ScrollAxis.start()
            ScrollGlide.isOn = model.settings.smoothScrolling
            model.settings.appIcon.apply()   // the Dock forgets a chosen icon between launches
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(model.isBusy ? 1 : 3))
            }
        }
        .task(id: model.settings.checksForUpdates) {
            while model.settings.checksForUpdates, !Task.isCancelled {
                await model.updater.check()
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
        .onOpenURL { model.open($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.portWillQuit() }
        .alert("Something went wrong", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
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
            case .starting(let message): return "\(game.name) · \(message)"
            case .playing: return "Playing \(game.name)"
            case .quitting: return "\(game.name) · Quitting…"
            case .stuck: return "\(game.name) got stuck while starting"
            case nil: continue
            }
        }
        if model.steamIsInBackground { return "Port's Steam is ready" }
        if model.steamIsRunning { return "Port's Steam is running" }
        if model.engineIsRunning { return "Engine running" }
        return "Idle"
    }

    var body: some View {
        HStack(spacing: 8) {
            // What's running, as a floating pill instead of a full-width strip.
            HStack(spacing: 7) {
                Circle()
                    .fill(model.engineIsRunning ? AnyShapeStyle(Theme.live) : AnyShapeStyle(Color.white.opacity(0.28)))
                    .frame(width: 6, height: 6)
                    .shadow(color: model.engineIsRunning ? Theme.live.opacity(0.7) : .clear, radius: 4)
                Text(status)
                    .foregroundStyle(.white.opacity(model.engineIsRunning ? 0.85 : 0.55))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if model.engineIsRunning {
                    Button { model.stop() } label: {
                        Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 2).padding(.trailing, -4)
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
        .padding(.horizontal, 14)
        .padding(.bottom, 12).padding(.top, 6)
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
