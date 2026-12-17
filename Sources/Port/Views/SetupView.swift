import SwiftUI

/// First run: a few choices, then one progress bar for the whole setup.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = Self.previewsChoices
    /// For rendering that page without clicking.
    @MainActor static var previewsChoices = false

    var body: some View {
        let setup = model.setup
        Group {
            if setup.isOnScreen { progress }
            else if setup.failure != nil { failed }
            else if isChoosing { choices }
            else { start }
        }
        .transition(.opacity)
    }

    private var start: some View {
        Opening(title: "Windows Steam,\non your Mac.", detail: "One-time setup. It takes a few minutes.") {
            Button("Set Up") { withAnimation(.easeOut(duration: 0.3)) { isChoosing = true } }.buttonStyle(SolidButton())
        }
    }

    private var choices: some View {
        Opening(title: "Make it yours.", detail: "You can change all of this later in Settings.", isQuiet: true) {
            SetupChoices()
            HStack(spacing: 10) {
                Button("Install") { withAnimation(.easeOut(duration: 0.3)) { model.setup.start() } }.buttonStyle(SolidButton())
                Button("Back") { withAnimation(.easeOut(duration: 0.3)) { isChoosing = false } }.buttonStyle(QuietButton(large: true))
            }
        }
    }

    private var progress: some View {
        let setup = model.setup, shown = setup.isComplete && !setup.isRunning ? 1 : setup.shown
        return Opening(title: "Windows Steam,\non your Mac.", detail: "One-time setup. It takes a few minutes.", isQuiet: true) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(.white).frame(width: max(4, geometry.size.width * shown))
                    }
                }
                .frame(height: 4)
                .animation(.linear(duration: 0.25), value: shown)
                HStack {
                    Text(shown == 1 ? "Ready" : setup.current?.title ?? "")
                    Spacer()
                    Text("\(Int(shown * 100))%").font(Theme.mono(12))
                }
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.dim)
            }
            HStack(alignment: .top, spacing: 12) {   // macOS asks these as Steam starts for the first time
                Image(systemName: "hand.raised.fill").font(.system(size: 15)).foregroundStyle(.white.opacity(0.75)).frame(width: 20)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your Mac may ask you two things").font(.system(size: 13, weight: .medium))
                    Text("If Port can find devices on your network, and if \u{201C}wine\u{201D} can accept connections. Wine is the part of Port that runs Windows games. Allow both, so Steam and multiplayer games can use your network.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private var failed: some View {
        Opening(title: "Setup\ndidn't finish.", detail: "Trying again carries on from where it stopped.", isQuiet: true) {
            Text(model.setup.failure ?? "").font(.system(size: 12.5)).foregroundStyle(Color.red.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Try Again") { model.setup.start() }.buttonStyle(SolidButton())
                Button("Show Log") { model.reveal(Paths.logs.appendingPathComponent("setup.log")) }.buttonStyle(QuietButton(large: true))
            }
        }
    }
}

/// How Port should look and behave. Each applies as it is chosen, and is in Settings later.
private struct SetupChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                ForEach([LibraryStyle.sidebar, .grid], id: \.self) { style in
                    let isChosen = model.settings.libraryStyle == style
                    Button { model.settings.libraryStyle = style } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            LibrarySketch(style: style)
                                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(isChosen ? 0.95 : 0.12), lineWidth: isChosen ? 2 : 1) }
                            HStack(spacing: 7) {
                                Text(style.title).font(.system(size: 12.5, weight: isChosen ? .semibold : .regular)).foregroundStyle(.white.opacity(isChosen ? 1 : 0.6))
                                if style == .sidebar {
                                    Text("Recommended").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                                        .padding(.horizontal, 7).padding(.vertical, 2).background(.white.opacity(0.12), in: Capsule())
                                }
                            }
                            .frame(height: 18)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            HStack(spacing: 14) {
                ForEach(AppIcon.allCases, id: \.self) { icon in
                    let isChosen = model.settings.appIcon == icon
                    Button { model.settings.appIcon = icon } label: {
                        IconTile(icon: icon, side: 34, isChosen: isChosen)
                    }
                    .buttonStyle(.plain).help(icon.title).accessibilityLabel("\(icon.title) icon").accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            VStack(spacing: 12) {
                choice("Show games in Spotlight and the Games app", $model.settings.showInGamesApp)
                choice("Show what you're playing on Discord", $model.settings.showOnDiscord)
                choice("Show an FPS counter in games", $model.settings.frameRateCounter)
            }
        }
    }

    private func choice(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small)
    }
}

/// A small drawing of the window in one of its layouts.
private struct LibrarySketch: View {
    let style: LibraryStyle

    var body: some View {
        HStack(spacing: 0) {
            if style == .sidebar {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<5, id: \.self) { row in
                        Capsule().fill(.white.opacity(row == 0 ? 0.55 : 0.2)).frame(width: [26, 32, 24, 34, 28][row], height: 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10).frame(width: 56, alignment: .leading).frame(maxHeight: .infinity).background(.white.opacity(0.07))
                VStack(alignment: .leading, spacing: 8) {
                    LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom).frame(height: 44)
                    Capsule().fill(.white.opacity(0.75)).frame(width: 34, height: 10).padding(.leading, 10)
                    Capsule().fill(.white.opacity(0.16)).frame(width: 86, height: 4).padding(.leading, 10)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 7) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 7) {
                            ForEach(0..<5, id: \.self) { place in
                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white.opacity([0.34, 0.2, 0.27, 0.16, 0.3][(place + row * 2) % 5]))
                            }
                        }
                    }
                }
                .padding(11)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 96)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
