import SwiftUI

/// The popover behind the sliders button.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            SettingToggle(title: "Keep Steam in the background",
                          detail: "Play opens the game without showing Steam, and Steam quits after you finish playing. It appears only when you open it or install a game.",
                          isOn: $model.settings.keepSteamInBackground)
            SettingToggle(title: "FPS counter",
                          detail: "A small frame-rate readout in the top-left corner of games, with frame times written to the log. Applies the next time you press Play.",
                          isOn: $model.settings.frameRateCounter)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Motion blur").font(.system(size: 13))
                    Spacer()
                    Picker("Motion blur", selection: $model.settings.motionBlur) {
                        ForEach(MotionBlur.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Text("Blend mixes each frame with the few before it, and needs a high frame rate to look smooth. Smooth works out how the picture moved and smears along it. Changes show in a running game within a second.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SettingToggle(title: "Show on Discord",
                          detail: "Your Discord status shows the game you're playing.",
                          isOn: $model.settings.showOnDiscord)
            SettingToggle(title: "Sharp text (Retina)",
                          detail: "Off draws at half resolution: blurrier, and lighter on the GPU. Restarts Steam. On a display that isn't Retina, Port leaves this off by itself.",
                          isOn: Binding(get: { model.settings.retina }, set: { model.setRetina($0) }))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("App icon").font(.system(size: 13))
                    Spacer()
                    Text(model.settings.appIcon.title).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 8), count: 6), alignment: .leading, spacing: 8) {
                    ForEach(AppIcon.allCases, id: \.self) { icon in
                        Button { model.settings.appIcon = icon } label: {
                            Group {
                                if let image = icon.image { Image(nsImage: image).resizable() } else { Theme.raised }
                            }
                            .frame(width: 38, height: 38)
                            .padding(2)
                            .background(model.settings.appIcon == icon ? Color.white.opacity(0.16) : .clear,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(icon.title)
                    }
                }
            }
            Divider()
            HStack {
                Button("Show Cellar") { model.reveal(Paths.drive) }
                Button("Show Logs") { model.reveal(Paths.logs.appendingPathComponent("steam.log")) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}

/// The popover behind the plus button: search the Steam store by name, or paste an app ID or store link.
struct AddGameView: View {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var results: [StoreResult] = []
    @State private var isSearching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search Steam, or paste an app ID or store link", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if let id = Steam.appID(from: query) ?? results.first?.id { install(id) } }
            if let id = Steam.appID(from: query) {
                row(title: "Install app \(String(id))", image: nil) { install(id) }
            } else if !results.isEmpty {
                VStack(spacing: 2) {
                    ForEach(results.prefix(7)) { result in
                        row(title: result.name, image: result.image) { install(result.id) }
                    }
                }
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(isSearching ? "Searching…" : "No games found.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
            Text("Steam opens to confirm the install.").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
        }
        .padding(14)
        .frame(width: 340)
        .task(id: query) {
            let term = query.trimmingCharacters(in: .whitespaces)
            guard term.count >= 2, Steam.appID(from: term) == nil else { results = []; return }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(300))   // wait for a pause in typing
            guard !Task.isCancelled else { return }
            let found = await Store.search(term)
            guard !Task.isCancelled else { return }
            results = found
            isSearching = false
        }
    }

    private func row(title: String, image: URL?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AsyncImage(url: image) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Theme.raised }
                    .frame(width: 64, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                Text(title).font(.system(size: 12.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func install(_ id: Int) {
        model.install(id)
        isPresented = false
    }
}
