import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var isAddingGame = false

    var body: some View {
        @Bindable var model = model
        Group {
            if model.needsSetup { SetupView() } else { LibraryView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bottomBar { StatusBar() }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(.white)
        .toolbar {
            if !model.needsSetup {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { isAddingGame = true } label: { Label("Install a Game", systemImage: "plus") }
                        .help("Install a game by its Steam app ID or store link")
                        .popover(isPresented: $isAddingGame, arrowEdge: .bottom) { AddGameView(isPresented: $isAddingGame) }
                    Button { model.openSteam() } label: { Label("Open Steam", systemImage: "macwindow") }
                        .help("Open Steam")
                    Button { model.isShowingSettings = true } label: { Label("Settings", systemImage: "slider.horizontal.3") }
                        .help("Settings")
                        .popover(isPresented: $model.isShowingSettings, arrowEdge: .bottom) { SettingsView() }
                }
            }
        }
        .task {
            model.settings.appIcon.apply()   // the Dock forgets a chosen icon between launches
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(model.isBusy ? 1 : 3))
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
    }
}

/// The strip along the bottom: what is running on the left, the engine on the right.
struct StatusBar: View {
    @Environment(AppModel.self) private var model

    private var status: String {
        for game in model.games {
            switch model.states[game.id] {
            case .starting(let message): return "\(game.name) · \(message)"
            case .playing: return "Playing \(game.name)"
            case nil: continue
            }
        }
        if model.steamIsRunning { return "Steam running" }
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
                    .help("Stop Steam and every game")
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .pill()
            Spacer(minLength: 12)
            Text(Engine.label)
                .font(Theme.mono(10.5))
                .foregroundStyle(Theme.faint)
                .lineLimit(1)
                .layoutPriority(1)
                .padding(.trailing, 4)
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

private extension View {
    /// Pins a bar to the bottom of the window the way the system does: on macOS 26 and later the content
    /// scrolls underneath it with the same edge treatment as the toolbar; earlier, the classic bar material.
    @ViewBuilder
    func bottomBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(macOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0) { bar() }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(.bar).overlay(alignment: .top) { Divider() }
            }
        }
    }
}
