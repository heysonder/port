import SwiftUI

/// The popover behind the sliders button.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Library").font(.system(size: 13))
                Spacer()
                Picker("Library", selection: $model.settings.libraryStyle) {
                    ForEach(LibraryStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
            SettingToggle(title: "Smooth scrolling", detail: "Port's pages glide after your fingers on the trackpad", isOn: $model.settings.smoothScrolling)
            SettingToggle(title: "Keep Port's Steam in the background",
                          detail: "Port has its own Steam, separate from Steam for Mac. It starts out of sight when Port opens, so games open faster, and quits when Port does. It appears only when you open it or install a game.",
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
            SettingToggle(title: "Show games in the Games app",
                          detail: "Your installed games get their own icons in the Games app and Spotlight, and open through Port.",
                          isOn: $model.settings.showInGamesApp)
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
