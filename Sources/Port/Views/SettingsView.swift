import SwiftUI

/// Port's settings window (⌘,).
struct SettingsView: View {
    static let width: CGFloat = 580

    enum Pane: String, CaseIterable {
        case general, games, steam, icon, storage, advanced, credits

        var title: String { self == .icon ? "Personalization" : rawValue.capitalized }   // "icon" is also what the last page shown is remembered by

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .games: "gamecontroller"
            case .steam: "cloud"
            case .icon: "paintbrush"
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
            case .icon: PersonalizationSettings()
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
    @State private var noticesAreQuiet = false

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
                    if Friends.helper != nil {
                        Toggle(isOn: $model.settings.showsFriends) {
                            Text("Friends")
                            Text("Who is online and what they're playing, while Steam is running.")
                        }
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
                    Toggle(isOn: $model.settings.patchNoteCards) {
                        Text("Patch notes as cards")
                        Text("Each section in its own card, with what every change did tagged: Fixed, Added, Adjusted.")
                    }
                }
            }
            Section("Around your Mac") {
                Toggle(isOn: $model.settings.downloadNotice) {
                    Text("Show a notification when a game is ready")
                    Text("Port's own, when a new game has finished downloading. Click it to open the game's page.")
                }
                .onChange(of: model.settings.downloadNotice) { _, isOn in if isOn { DownloadNotice.shared.askPermission() } }
                if model.settings.downloadNotice, noticesAreQuiet {
                    LabeledContent {
                        Button("Open System Settings…") { DownloadNotice.shared.openSystemSettings() }
                    } label: {
                        Label("macOS is hiding Port's notifications", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                        Text("Allow them there, and pick Temporary or Persistent as the alert style.")
                    }
                }
                Toggle(isOn: $model.settings.showInGamesApp) {
                    Text("Show games in the Games app")
                    Text("Each installed game also gets its own icon in Spotlight, and opens through Port.")
                }
                Toggle(isOn: $model.settings.showOnDiscord) {
                    Text("Show what you're playing on Discord")
                }
            }
        }
        .task { noticesAreQuiet = await DownloadNotice.shared.isKeptQuiet() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in   // back from System Settings
            Task { noticesAreQuiet = await DownloadNotice.shared.isKeptQuiet() }
        }
    }
}

private struct GameSettings: View {
    @Environment(AppModel.self) private var model

    private var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    /// Classic is Port 1.1's own window code, built for Intel, which Iridium 27 (all Apple silicon) can't load.
    private var hasClassic: Bool { model.engineInUse != .iridium27 }

    /// Without a notch the two kinds of space are the same. Classic is offered only where it works, but stays
    /// listed while it is still the setting, so the picker shows what is chosen.
    private var fullScreenChoices: [FullScreen] {
        FullScreen.allCases.filter {
            ($0 != .belowNotch || hasNotch || model.settings.fullScreen == .belowNotch)
                && ($0 != .desktop || hasClassic || model.settings.fullScreen == .desktop)
        }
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
        case .desktop: hasClassic ? "Games open over your desktop, exactly as in Port 1.1."
            : "Classic needs Port 1.1's window code, which is for Intel and doesn't run on Iridium 27. Games open over your desktop with the engine's own window code. Pick another to give them a space."
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                if EngineKind.active != .iridium27 {   // only Iridium 27 has Port's own counter
                    Toggle(isOn: $model.settings.frameRateCounter) {
                        Text("FPS counter")
                        Text("A small readout in the top-left corner of games.")
                    }
                } else {
                Picker(selection: Binding<FrameRateStyle?>(
                    get: { model.settings.frameRateCounter ? model.settings.frameRateStyle : nil },
                    set: { model.settings.frameRateCounter = $0 != nil; if let style = $0 { model.settings.frameRateStyle = style } })) {
                    Text("Off").tag(FrameRateStyle?.none)
                    ForEach(FrameRateStyle.allCases, id: \.self) { Text($0.title).tag(FrameRateStyle?.some($0)) }
                } label: {
                    Text("FPS counter")
                    Text("A small readout in the top-left corner of games. Port's is a bare number; Apple's is the Metal overlay.")
                }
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

private struct PersonalizationSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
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
            } header: {
                Text("App icon")
            } footer: {
                Text("The Dock and Finder use it too.")
            }
            Section("Sounds") {
                Picker(selection: $model.settings.downloadSound) {
                    ForEach(DownloadSound.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Download finished")
                    Text("Plays when a new game is ready. Choose one to hear it.")
                }
                .onChange(of: model.settings.downloadSound) { _, sound in sound.play() }
                Toggle(isOn: $model.settings.questionSound) {
                    Text("Steam needs an answer")
                    Text("Plays when a game can't start until you answer a question.")
                }
                .onChange(of: model.settings.questionSound) { _, isOn in if isOn { Sounds.play(Sounds.question) } }
                Toggle(isOn: $model.settings.problemSound) {
                    Text("Something went wrong")
                    Text("A puzzled hum when Port has a problem to tell you about.")
                }
                .onChange(of: model.settings.problemSound) { _, isOn in if isOn { Sounds.play(Sounds.problem) } }
            }
        }
    }
}

private struct AdvancedSettings: View {
    @Environment(AppModel.self) private var model
    @State private var asksToReset = false
    @State private var asksToRemoveBackup = false
    @State private var backupFailed = false
    @State private var backupSize: Int64?
    @Environment(\.openWindow) private var openWindow

    private var backupQuestion: String {
        "Remove the Iridium 26 backup?" + (backupSize.map { " It frees about \(ByteCountFormatter.string(fromByteCount: $0, countStyle: .file))." } ?? "")
    }

    private func measureBackup() {
        backupSize = nil
        Task { backupSize = await Task.detached(priority: .userInitiated) { AppModel.iridium26BackupSize() }.value }
    }

    private var engineDetail: String {
        model.engineInUse == .iridium27
            ? "Recommended. Runs games on Apple silicon without Rosetta."
            : "Runs games through Rosetta. The engine Port comes with."
    }

    private var engineFooter: String {
        if model.isLeavingIridium27 { return "Port's window says what \(model.hasIridium26Backup ? "going back" : "switching") means. Nothing changes until you confirm there." }
        if model.isConsideringIridium27, model.wantedEngine == model.engineInUse { return "Port's window says what moving means. Nothing changes until you confirm there." }
        if model.wantedEngine != model.engineInUse {
            return model.states.isEmpty ? "Moving. Port stops its Steam first." : "Once you quit your game. Port stops its Steam to do it."
        }
        if model.engineInUse == .iridium27 {
            return model.hasIridium26Backup
                ? "Iridium 26 is kept as a backup, as it was on the day you moved, until you remove it."
                : "Iridium 26 is the older engine, which runs through Rosetta. Try it if a game won't start on Iridium 27. It is set up fresh: you sign in again, and games download again."
        }
        if !model.iridium27IsAvailable { return "Iridium 27 needs macOS \(Iridium27Download.minimumMacOS) or later." }
        return "Iridium 27 is recommended for this Mac: faster in Counter-Strike 2 and Deadlock so far. Your games, saves and sign-in come with you, and Iridium 26 stays as a backup."
    }

    /// Opens Port's window, where the move, its setup and the questions about going back are.
    private func showWindow() { openWindow(id: "main"); NSApp.activate() }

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
        case .blend: "Mixes each frame with the few before it. Needs a high frame rate to look smooth." + blurStartNote
        case .flow: "Works out how the picture moved and smears along it." + blurStartNote
        }
    }

    /// Iridium 27 (patch 0128) makes a game able to blur only when it starts with blur on, so that off costs nothing.
    private var blurStartNote: String {
        model.engineInUse == .iridium27 ? " Turning it on takes effect the next time a game starts." : ""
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
            Section {
                LabeledContent {
                    if model.engineInUse == .iridium26 {
                        // Already showing: it brings Port's window back, in case it was closed or is behind.
                        Button("Move to Iridium 27…") { model.isConsideringIridium27 = true; showWindow() }
                            .disabled(!model.iridium27IsAvailable || model.wantedEngine != model.engineInUse)
                    } else if model.needsSetup {
                        Button("Continue Setup…") { showWindow() }   // the move's setup, if its window was closed
                    }
                } label: {
                    Text(model.engineInUse == .iridium27 ? "Iridium 27" : "Iridium 26")
                    Text(engineDetail)
                }
                if model.engineInUse == .iridium27 {
                    // Going back is for who moved from Iridium 26. Others started on 27, or removed the backup.
                    LabeledContent(model.hasIridium26Backup ? "Go back" : "Older engine") {
                        Button(model.hasIridium26Backup ? "Go Back to Iridium 26…" : "Switch to Iridium 26…") {
                            if model.needsSetup { model.settings.engine = .iridium26 } else { model.isLeavingIridium27 = true }
                            showWindow()
                        }
                        .disabled(model.wantedEngine != model.engineInUse)
                    }
                    if model.hasIridium26Backup {
                        LabeledContent("Backup") {
                            Button("Remove Iridium 26 Backup…") { asksToRemoveBackup = true; measureBackup() }
                                .disabled(!model.states.isEmpty || model.needsSetup)
                        }
                    }
                }
            } header: {
                Text("Engine")
            } footer: {
                Text(engineFooter)
            }
            .confirmationDialog(backupQuestion, isPresented: $asksToRemoveBackup, titleVisibility: .visible) {
                Button("Remove Backup", role: .destructive) {
                    Task { backupFailed = !(await model.removeIridium26Backup()) }
                }
            } message: {
                Text("Iridium 26's engine and its Steam, games and saves as they were on the day you moved. Iridium 27 keeps everything it has. This can't be undone; going back to Iridium 26 afterwards means setting it up fresh.")
            }
            .alert("The backup wasn't removed", isPresented: $backupFailed) {} message: {
                Text("Something is still running. Stop Steam, then try again.")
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
                    Text("When a game has two different saves, or they can't be synced, Port asks what to do instead of showing Steam's window. Steam restarts once to take the answer.")
                }
                // Both engines: on Iridium 27 (patch 0128) it is the two frames in hand; its mouse is Wine's own.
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
                row("CodeWeavers", model.engineInUse == .iridium27 ? "Iridium 26 is built from the Wine source they publish for CrossOver 26.3. Iridium 27 is Wine 12 itself, with Port's own changes." : "Port's engine is built from the Wine source they publish for CrossOver 26.3, with Port's own changes.", "https://www.codeweavers.com/crossover")
                row("D3DMetal", "Turns Windows graphics into Metal. Part of Apple's Game Porting Toolkit, under Apple's own license.", "https://developer.apple.com/games/game-porting-toolkit/")
                row("Salamander Grand Piano", "Alexander Holm's piano recordings, under CC BY 3.0. The Still sound and the piano in the setup music are made from them.", "https://archive.org/details/SalamanderGrandPianoV3")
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
                if model.engineInUse == .iridium27 {
                    // Iridium 27 is Wine 12 itself, and its changes come inside the engine Port downloaded.
                    LabeledContent {
                        Button("Download") { NSWorkspace.shared.open(URL(string: "https://dl.winehq.org/wine/source/12.0/wine-12.0-rc3.tar.xz")!) }
                    } label: {
                        Text("Wine's source code")
                        Text("Wine 12.0-rc3, which Iridium 27 starts from, published by the Wine project.")
                    }
                } else {
                    LabeledContent {
                        Button("Download") { NSWorkspace.shared.open(URL(string: "https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz")!) }
                    } label: {
                        Text("Wine's source code")
                        Text("The version Port starts from, published by CodeWeavers.")
                    }
                }
                LabeledContent {
                    Button("Show in Finder") {
                        let inEngine = Paths.engine(for: .iridium27).appendingPathComponent("share/port/Changes to Wine")
                        if model.engineInUse == .iridium27, FileManager.default.fileExists(atPath: inEngine.path) { model.reveal(inEngine) }
                        else if let folder = Bundle.main.url(forResource: "Changes to Wine", withExtension: nil) { model.reveal(folder) }
                    }
                } label: {
                    Text("What Port changed")
                    Text("Each change made to Wine for Port, and how to build it yourself.")
                }
            }
        }
    }
}
