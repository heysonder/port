import SwiftUI

/// The library as a list down the side, with Home, Discover or the chosen game's page beside it.
struct SidebarLibrary: View {
    @Environment(AppModel.self) private var model
    @State private var uninstalling: Game?

    private enum Place: Hashable { case home, discover, game(Int) }

    private var selection: Binding<Place?> {
        Binding {
            model.isDiscovering ? .discover : model.viewedGame.map { .game($0.id) } ?? .home
        } set: { place in
            switch place {
            case .home: (model.viewing, model.isDiscovering) = (nil, false)
            case .discover: (model.previewing, model.isBrowsingSale, model.isDiscovering) = (nil, false, true)
            case .game(let id): model.viewing = id
            case nil: break
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Label("Home", systemImage: "house").padding(.vertical, 4).tag(Place.home)
                Label("Discover", systemImage: "sparkles").padding(.vertical, 4).tag(Place.discover)
                if !model.games.isEmpty { Section("Games") {
                    if model.stores.connected.isEmpty {
                        rows(model.games)
                    } else {
                        ForEach(StoreKind.allCases, id: \.self) { kind in
                            let games = model.games.filter { $0.store == kind }
                            if !games.isEmpty {
                                Text(kind.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).selectionDisabled()
                                rows(games)
                            }
                        }
                    }
                } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !model.games.isEmpty || model.engineIsRunning || model.stores.hasLauncher { StatusBar() } }
            .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
        } detail: {
            Group {
                if model.isDiscovering {
                    DiscoverView()
                } else if let game = model.viewedGame {
                    GamePage(game: game, startsExpanded: model.showsMoreInfo).id(game.id)
                } else if model.games.isEmpty {
                    WelcomeView()
                } else {
                    HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
        }
        .confirmsUninstall(of: $uninstalling)
    }

    private func rows(_ games: [Game]) -> some View {
        ForEach(games) { game in
            SidebarRow(game: game, state: model.states[game.id])
                .tag(Place.game(game.id))
                .contextMenu { GameMenu(game: game, showsPageItem: false) { uninstalling = game } }
        }
    }
}

private struct SidebarRow: View {
    @Environment(AppModel.self) private var model
    let game: Game
    let state: AppModel.GameState?

    private var status: String? {
        switch state {
        case .playing: "Playing"
        case .quitting: "Quitting…"
        case .starting(let message): message
        case .stuck: "Got stuck"
        case nil: game.downloadStatus
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            // Steam fetches the icon with the game, so it is looked for again once that is done.
            Picture(key: "icon \(game.id) \(game.isInstalled) \(model.iconsMade)", contentMode: .fit, blur: 6, load: {
                let id = game.id
                return await Task.detached(priority: .utility) { GameShortcuts.icon(for: id, side: 96) }.value
            }, missing: { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.raised).padding(3) })
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(game.name).font(.system(size: 13)).lineLimit(1)
                if let status { Text(status).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if state == .playing { Circle().fill(Theme.live).frame(width: 6, height: 6) }
        }
        .padding(.vertical, 2)
        .help(game.name)
    }
}

/// What can be done with a game, for its context menu.
struct GameMenu: View {
    @Environment(AppModel.self) private var model
    let game: Game
    var showsPageItem = true
    let uninstall: () -> Void

    var body: some View {
        if case .starting = model.states[game.id] {
            Button("Cancel") { model.end(game) }
        } else if model.states[game.id] != nil {
            Button(model.quitWording(for: game)) { model.end(game) }
        } else {
            Button("Play") { model.play(game) }.disabled(!game.isInstalled || game.cantRun)
        }
        if showsPageItem { Button("Game Page") { model.viewing = game.id } }
        Divider()
        Button("Show in Finder") { model.reveal(game.folder) }
        Button("Didn't Work…") { model.open(.report(game, nil)) }.disabled(!game.isInstalled)
        Button("Uninstall…", role: .destructive, action: uninstall)
    }
}

private struct UninstallConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var game: Game?

    func body(content: Content) -> some View {
        content.confirmationDialog("Uninstall \(game?.name ?? "this game")?", isPresented: Binding(get: { game != nil }, set: { if !$0 { game = nil } }),
                                   presenting: game) { game in
            Button("Uninstall", role: .destructive) { model.delete(game) }
            Button("Cancel", role: .cancel) {}
        } message: { game in
            Text("This removes its \(game.sizeLabel) of files from this Mac. You can install it again from Port.")
        }
    }
}

extension View {
    /// Asks before uninstalling whichever game is set.
    func confirmsUninstall(of game: Binding<Game?>) -> some View { modifier(UninstallConfirmation(game: game)) }
}
