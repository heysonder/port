import SwiftUI

/// Port's settings window (⌘,).
struct SettingsView: View {
    static let width: CGFloat = 580

    enum Pane: String, CaseIterable {
        case general, games, steam, icon, storage, advanced, credits

        var title: String { self == .icon ? "App Icon" : rawValue.capitalized }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .games: "gamecontroller"
            case .steam: "cloud"
            case .icon: "app.dashed"
            case .advanced: "wrench.and.screwdriver"
            case .credits: "heart"
            case .storage: "internaldrive"
            }
        }

        @MainActor @ViewBuilder var content: some View {
            switch self {
            case .general: GeneralSettings()
            case .games: GameSettings()
            case .steam: SteamSettings()
            case .icon: IconSettings()
            case .advanced: AdvancedSettings()
            case .credits: CreditsSettings()
            case .storage: StorageSettings()
            }
        }
    }

    @AppStorage("settingsPane") private var pane = Pane.general

    var body: some View {
        TabView(selection: $pane) {
            ForEach(Pane.allCases, id: \.self) { pane in
                pane.content
                    .formStyle(.grouped)
                    .fixedSize(horizontal: false, vertical: pane != .storage)   // that one can be long, and scrolls
                    .frame(height: pane == .storage ? 600 : nil)
                    .tabItem { Label(pane.title, systemImage: pane.symbol) }
                    .tag(pane)
            }
        }
        .frame(width: Self.width)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Port's window") {
                Picker("Library", selection: $model.settings.libraryStyle) {
                    ForEach(LibraryStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $model.settings.smoothScrolling) {
                    Text("Smooth scrolling")
                    Text("Pages glide after your fingers on the trackpad.")
                }
            }
            if model.settings.libraryStyle == .sidebar {   // the grid has no Home
                Section("Home") {
                    Toggle(isOn: $model.settings.largeHomeBanner) {
                        Text("Large banner")
                        Text("The game you played last fills the top of Home, as it did before, where now it is a card.")
                    }
                    Toggle(isOn: $model.settings.showsThisWeek) {
                        Text("This Week")
                        Text("How long you played each day.")
                    }
                    Toggle(isOn: $model.settings.showsAchievements) {
                        Text("Achievements")
                        Text("Your latest, and the ones you're closest to.")
                    }
                    Toggle(isOn: $model.settings.showsNews) {
                        Text("What's New")
                        Text("Updates and news for the games you have installed.")
                    }
                }
            }
            Section("Around your Mac") {
                Toggle(isOn: $model.settings.showInGamesApp) {
                    Text("Show games in the Games app")
                    Text("Each installed game also gets its own icon in Spotlight, and opens through Port.")
                }
                Toggle(isOn: $model.settings.showOnDiscord) {
                    Text("Show what you're playing on Discord")
                }
            }
        }
    }
}

private struct GameSettings: View {
    @Environment(AppModel.self) private var model

    private var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    /// Without a notch the two kinds of space are the same.
    private var fullScreenChoices: [FullScreen] {
        FullScreen.allCases.filter { $0 != .belowNotch || hasNotch || model.settings.fullScreen == .belowNotch }
    }

    /// The size a share of the main display comes to, as games will see it.
    private func resolutionTitle(_ share: Double) -> String {
        guard let screen = NSScreen.screens.first else { return "\(Int(share * 100))%" }
        let scale = (model.settings.retina ? screen.backingScaleFactor : 1) * share
        let size = "\(Int((screen.frame.width * scale).rounded())) × \(Int((screen.frame.height * scale).rounded()))"
        return share == 1 ? "\(size) (full)" : size
    }

    private var fullScreenDetail: String {
        switch model.settings.fullScreen {
        case .wholeScreen: hasNotch ? "Games get their own space and use the whole display, with the notch over the picture." : "Games get their own space, like any Mac app."
        case .belowNotch: "Games get their own space and start right below the notch."
        case .desktop: "Games open over your desktop, exactly as in Port 1.1."
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle(isOn: $model.settings.frameRateCounter) {
                    Text("FPS counter")
                    Text("A small readout in the top-left corner of games.")
                }
                Toggle(isOn: Binding(get: { model.settings.retina }, set: { model.setRetina($0) })) {
                    Text("Full Retina resolution")
                    Text("Off draws at half the resolution, which is blurrier and easier on the graphics chip.")
                }
                Picker(selection: $model.settings.renderScale) {
                    ForEach(Settings.renderScales, id: \.self) { Text(resolutionTitle($0)).tag($0) }
                } label: {
                    Text("Game resolution")
                    Text(model.settings.fullScreen == .desktop ? "Classic full screen always uses the display's own."
                         : model.settings.renderScale < 1 ? "Games start with fewer pixels and Port stretches the picture to fill the display. Faster and softer. A game's own menu offers the other sizes."
                         : "Games start with every pixel of the display. A game's own menu offers smaller sizes.")
                }
                .disabled(model.settings.fullScreen == .desktop)
                Picker(selection: $model.settings.fullScreen) {
                    ForEach(fullScreenChoices, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Full screen")
                    Text(fullScreenDetail)
                }
            } header: {
                Text("Picture")
            } footer: {
                Text("These apply the next time you press Play. Port restarts its Steam to do it.")
            }
        }
    }
}

private struct SteamSettings: View {
    @Environment(AppModel.self) private var model
    @State private var asksToStop = false

    private var status: String {
        if model.steamIsInBackground { return "Ready in the background" }
        if model.steamIsRunning { return "Running" }
        return model.engineIsRunning ? "Starting or stopping" : "Not running"
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        Button("Open") { model.openSteam() }.disabled(model.needsSetup)
                        Button("Stop") { if model.states.isEmpty { model.stop() } else { asksToStop = true } }.disabled(!model.engineIsRunning)
                    }
                    .fixedSize()
                } label: {
                    Text("Port's Steam")
                    Text(status)
                }
            } footer: {
                Text("Port has its own copy of Steam for Windows, separate from Steam for Mac.")
            }
            Section {
                Toggle(isOn: $model.settings.keepSteamInBackground) {
                    Text("Keep Steam in the background")
                    Text("Steam starts out of sight with Port, so games open faster, and quits when Port does.")
                }
                Toggle(isOn: $model.settings.closeSteamWhenIdle) {
                    Text("Close Steam when no game is open")
                    Text("Steam starts when you press Play and quits after the game. Games take longer to open.")
                }
            }
        }
        .confirmationDialog("Stop Steam and close your game?", isPresented: $asksToStop) {
            Button("Stop Steam", role: .destructive) { model.stop() }
        } message: {
            Text("A game is open. Anything it hasn't saved will be lost.")
        }
    }
}

private struct IconSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 16) {
                    ForEach(AppIcon.allCases, id: \.self) { icon in
                        let isChosen = model.settings.appIcon == icon
                        Button { model.settings.appIcon = icon } label: {
                            VStack(spacing: 6) {
                                IconTile(icon: icon, side: 64, isChosen: isChosen)
                                Text(icon.title).font(.system(size: 11, weight: isChosen ? .semibold : .regular))
                                    .foregroundStyle(isChosen ? .primary : .secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
            } footer: {
                Text("The Dock and Finder use it too.")
            }
        }
    }
}

private struct AdvancedSettings: View {
    @Environment(AppModel.self) private var model
    @State private var asksToReset = false
    @Environment(\.openWindow) private var openWindow

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    /// The installed engine's version. The engine is called Iridium.
    private var engineVersion: String? {
        (try? String(contentsOf: Paths.engineVersion, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var blurDetail: String {
        switch model.settings.motionBlur {
        case .off: "Port adds no blur. A game's own motion blur setting still works."
        case .blend: "Mixes each frame with the few before it. Needs a high frame rate to look smooth."
        case .flow: "Works out how the picture moved and smears along it."
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Updates") {
                LabeledContent {
                    if let update = model.updater.available {
                        Button("Get Port \(update.version)…") { model.open(.update(update)); openWindow(id: "main") }
                    } else {
                        Button("Check Now") { Task { await model.updater.check() } }.disabled(model.updater.isChecking)
                    }
                } label: {
                    Text("Port \(version)")
                    Text([engineVersion.map { "Iridium \($0) engine" }, model.updater.lastCheck].compactMap { $0 }.joined(separator: " · "))
                }
                Toggle(isOn: $model.settings.checksForUpdates) {
                    Text("Look for updates")
                    Text("Nothing installs until you click.")
                }
            }
            Section("Looking into problems") {
                Toggle(isOn: $model.settings.recordsFreezes) {
                    Text("Record freezes")
                    Text("The log notes what a game was doing when it froze.")
                }
                LabeledContent("Log") {
                    Button("Show in Finder") { model.reveal(Paths.logs.appendingPathComponent("steam.log")) }
                }
                LabeledContent("Windows files") {
                    Button("Show in Finder") { model.reveal(Paths.drive) }
                }
            }
            Section("Experiments") {
                Toggle(isOn: $model.settings.asksForSteam) {
                    Text("Ask Steam's questions in Port")
                    Text("When a game has two different saves, Port asks which to keep instead of showing Steam's window. Steam restarts once to take the answer.")
                }
                Toggle(isOn: $model.settings.competitive) {
                    Text("Competitive mode")
                    Text("Less delay between your hand and the screen, for a little less frame rate. Takes effect the next time a game starts.")
                }
                Picker(selection: $model.settings.motionBlur) {
                    ForEach(MotionBlur.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Added motion blur")
                    Text(blurDetail)
                }
                .pickerStyle(.segmented)
            }
            Section {
                LabeledContent("Reset settings") {
                    Button("Reset…") { asksToReset = true }
                }
                LabeledContent {
                    Button("Uninstall…") { model.uninstall = UninstallFlow(); openWindow(id: "main") }.disabled(model.uninstall != nil)
                } label: {
                    Text("Uninstall Port")
                    Text("Removes Port and every file it put on this Mac.")
                }
            }
        }
        .confirmationDialog("Reset all of Port's settings?", isPresented: $asksToReset) {
            Button("Reset Settings", role: .destructive) { model.resetSettings() }
        } message: {
            Text("Every choice in this window goes back to how Port came.")
        }
    }
}

/// Who made what Port is built on. Wine's license asks for this, and for a way to its source.
private struct CreditsSettings: View {
    @Environment(AppModel.self) private var model

    private func row(_ name: String, _ detail: String, _ address: String) -> some View {
        LabeledContent {
            Button("Website") { NSWorkspace.shared.open(URL(string: address)!) }
        } label: {
            Text(name)
            Text(detail)
        }
    }

    var body: some View {
        Form {
            Section {
                row("Wine", "Runs Windows programs on the Mac. Made by the Wine project's authors.", "https://www.winehq.org")
                row("CodeWeavers", "Port's engine is built from the Wine source they publish for CrossOver 26.3, with Port's own changes.", "https://www.codeweavers.com/crossover")
                row("D3DMetal", "Turns Windows graphics into Metal. Part of Apple's Game Porting Toolkit, under Apple's own license.", "https://developer.apple.com/games/game-porting-toolkit/")
                row("MoltenVK, FreeType, GnuTLS and SDL", "Open source libraries that Wine uses.", "https://github.com/KhronosGroup/MoltenVK")
            } header: {
                Text("Port is built on")
            } footer: {
                Text("Port isn't made or endorsed by CodeWeavers, Apple, Valve or the Wine project.")
            }
            Section {
                LabeledContent {
                    Button("Show") { if let file = Bundle.main.url(forResource: "LGPL-2.1", withExtension: "txt") { NSWorkspace.shared.open(file) } }
                } label: {
                    Text("Wine's license")
                    Text("LGPL 2.1 or later. You may change Wine and share it, with its source.")
                }
                LabeledContent {
                    Button("Show") { if let file = Bundle.main.url(forResource: "Apple Game Porting Toolkit License", withExtension: "pdf") { NSWorkspace.shared.open(file) } }
                } label: {
                    Text("D3DMetal's license")
                    Text("Apple's terms. It can be shared for free, not sold.")
                }
                LabeledContent {
                    Button("Show") { if let file = Bundle.main.url(forResource: "Third-Party Notices", withExtension: "txt") { NSWorkspace.shared.open(file) } }
                } label: {
                    Text("Everything else")
                    Text("The other libraries and their licenses.")
                }
                LabeledContent {
                    Button("Download") { NSWorkspace.shared.open(URL(string: "https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz")!) }
                } label: {
                    Text("Wine's source code")
                    Text("The version Port starts from, published by CodeWeavers.")
                }
                LabeledContent {
                    Button("Show in Finder") { if let folder = Bundle.main.url(forResource: "Changes to Wine", withExtension: nil) { model.reveal(folder) } }
                } label: {
                    Text("What Port changed")
                    Text("Each change made to Wine for Port, and how to build it yourself.")
                }
            }
        }
    }
}
