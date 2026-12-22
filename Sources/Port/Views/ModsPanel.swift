import SwiftUI
import UniformTypeIdentifiers

/// A game's mods: adding one, turning them on and off, and taking them out again.
struct ModsPanel: View {
    @Environment(AppModel.self) private var model
    let game: Game

    @State private var removing: Mod?
    @State private var renaming: Mod?
    @State private var newName = ""

    private var mods: [Mod] { model.mods.found[game.id] ?? [] }
    private var isChanging: Bool { model.mods.changing != nil || model.mods.arriving != nil }
    private var waitsFor: String? { model.whyModsWait(for: game) }

    var body: some View {
        PanelFrame(height: 560) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(game.name) mods").font(.system(size: 20, weight: .bold))
                        Text((ModGames.rules(for: game.id)?.linkScheme == nil ? "Drop a mod here, or choose one you’ve downloaded." : "Drop a mod here, choose one you’ve downloaded, or press 1-Click Install on GameBanana.") + " Mods come from other players: neither Port nor the game’s makers have checked them.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    if let waitsFor { notice(waitsFor, symbol: "pause.circle.fill", color: Theme.dim) }
                    if let problem = model.mods.problem { notice(problem, symbol: "exclamationmark.triangle.fill", color: Theme.warning) }
                    if mods.isEmpty { empty } else { VStack(spacing: 8) { ForEach(mods) { row($0) } } }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(28)
            }
        } buttons: {
            Button { choose() } label: { BusyLabel(text: model.mods.arriving.map { "Downloading \(Int($0 * 100))%" } ?? (isChanging ? "Working…" : "Add Mod…"), isBusy: isChanging, color: .white) }
                .buttonStyle(QuietButton(large: true)).disabled(isChanging || waitsFor != nil)
                .help(ModGames.rules(for: game.id)?.accepts ?? "")
        }
        .takesMods(for: game)
        .task { await model.mods.look(at: game) }
        .onDisappear { model.mods.problem = nil }
        .alert("Rename Mod", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { mod in
            TextField("Name", text: $newName)
            Button("Rename") { let name = newName; model.changeMods(of: game) { await $0.rename(mod, to: name, in: game) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the name in Port changes.")
        }
        .confirmationDialog("Remove \(removing?.name ?? "this mod")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { mod in
            Button("Remove", role: .destructive) { model.changeMods(of: game) { await $0.remove(mod, from: game) } }
            Button("Cancel", role: .cancel) {}
        } message: { mod in
            Text("Its files are deleted from the game. To keep it for later, turn it off instead." + (mod.canAddAgain ? "" : " Port can’t put this one back."))
        }
    }

    private func rename(_ mod: Mod) { newName = mod.name; renaming = mod }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 24)).foregroundStyle(Theme.dim)
            Text("No mods yet").font(.system(size: 13.5, weight: .medium))
            Text(ModGames.rules(for: game.id)?.accepts ?? "").font(.system(size: 12)).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 44)
        .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
    }

    private func row(_ mod: Mod) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mod.name).font(.system(size: 13.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(ByteCountFormatter.string(fromByteCount: mod.size, countStyle: .file) + (mod.detail.map { " · " + $0 } ?? ""))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            }
            .opacity(mod.isOn ? 1 : 0.55)
            Spacer(minLength: 8)
            if mod.canRename {
                Button { rename(mod) } label: { Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Rename").accessibilityLabel("Rename \(mod.name)")
            }
            Button { removing = mod } label: { Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 26, height: 26).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Remove").accessibilityLabel("Remove \(mod.name)")
            Toggle(mod.name, isOn: Binding(get: { mod.isOn }, set: { on in model.changeMods(of: game) { await $0.turn(mod, on: on, in: game) } }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
        .disabled(isChanging || waitsFor != nil)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func notice(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5))
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true   // Safari unpacks a .zip as it downloads it
        panel.allowedContentTypes = ModPackage.archives.union(ModGames.rules(for: game.id)?.kinds ?? []).compactMap { UTType(filenameExtension: $0) } + [.folder]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.message = "Choose a mod for \(game.name)"
        panel.prompt = "Add"
        panel.begin { answer in
            guard answer == .OK else { return }
            let files = panel.urls
            Task { @MainActor in model.addMods(files, to: game) }
        }
    }
}

extension AppModel {
    /// Why a game's mods can't be changed right now, or nil if they can. A game reads them as it starts and keeps
    /// them open, and Steam checks its files as it updates.
    func whyModsWait(for game: Game) -> String? {
        if states[game.id] != nil { return "Quit \(game.name) to change its mods." }
        if !game.isInstalled || game.isUpdating { return "Steam is updating \(game.name). Its mods can be changed when that is done." }
        return nil
    }

    func changeMods(of game: Game, _ work: @escaping (Mods) async -> Void) {
        guard whyModsWait(for: game) == nil else { return }   // the page may not have noticed yet
        Task { await work(mods) }
    }

    /// A mod asked for on GameBanana. Its game may not have been looked at yet, when the link is what opened Port.
    func addMod(_ link: ModLink) {
        guard let game = games.first(where: { $0.id == link.game }) else { error = "Install the game in Port first, then add the mod again."; return }
        viewing = game.id
        open(.mods(game))
        if let wait = whyModsWait(for: game) { mods.problem = wait + " Then press 1-Click Install again."; return }
        Task {
            guard let download = await mods.fetch(link) else { open(.mods(game)); return }   // in case it was closed meanwhile
            if let now = games.first(where: { $0.id == game.id }), let wait = whyModsWait(for: now) {
                open(.mods(now))
                mods.problem = wait + " Then press 1-Click Install again."
            } else {
                await mods.add([download.file], named: download.name, to: game)
                if mods.problem != nil { open(.mods(game)) }
            }
            download.cleanUp()
        }
    }

    /// Files dropped on a game's page or chosen in its mods. The panel opens to show what became of them.
    func addMods(_ files: [URL], to game: Game) {
        if panel != .mods(game) { open(.mods(game)) }
        changeMods(of: game) { await $0.add(files, to: game) }
    }
}

extension View {
    /// Takes a mod dropped from Finder, for a game Port knows how to add mods to.
    @ViewBuilder func takesMods(for game: Game, when isHere: Bool = true) -> some View {
        if isHere, Mods.areKnown(for: game.id) { modifier(ModDrop(game: game)) } else { self }
    }
}

private struct ModDrop: ViewModifier {
    @Environment(AppModel.self) private var model
    let game: Game
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { files, _ in
                let files = files.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                model.addMods(files, to: game)
                return true
            } isTargeted: { isOver = $0 }
            .overlay {
                if isOver {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 2).padding(6).allowsHitTesting(false)
                }
            }
    }
}
