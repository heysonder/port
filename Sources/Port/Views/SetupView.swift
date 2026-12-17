import SwiftUI

/// First run: one button, then one progress bar for the whole setup, with a few choices to make meanwhile.
struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let setup = model.setup
        let isDone = setup.isComplete && !setup.isRunning
        Opening(title: "Windows Steam,\non your Mac.", detail: "One-time setup. A few minutes, and nothing else pops up.", isQuiet: setup.isOnScreen) {
            if setup.isRunning || isDone {
                VStack(alignment: .leading, spacing: 10) {
                    let shown = isDone ? 1 : setup.shown
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(.white).frame(width: max(4, geometry.size.width * shown))
                        }
                    }
                    .frame(height: 4)
                    .animation(.linear(duration: 0.25), value: shown)
                    HStack {
                        Text(isDone ? "Ready" : setup.current?.title ?? "")
                        Spacer()
                        Text("\(Int(shown * 100))%").font(Theme.mono(12))
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.dim)
                }
                SetupChoices()
                Button("Continue") { withAnimation(.easeOut(duration: 0.3)) { setup.isOnScreen = false } }
                    .buttonStyle(SolidButton()).disabled(!isDone)
            } else {
                HStack(spacing: 14) {
                    Button(setup.failure == nil ? "Set Up" : "Try Again") { setup.start() }
                        .buttonStyle(SolidButton())
                    if setup.failure != nil {
                        Button("Show Log") { model.reveal(Paths.logs.appendingPathComponent("setup.log")) }
                            .buttonStyle(QuietButton())
                    }
                }
                if let failure = setup.failure {
                    Text(failure)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.red.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// How Port should look and behave. Each applies as it is chosen, and is in Settings later.
private struct SetupChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 20) {
            Text("Make it yours while you wait").font(.system(size: 15, weight: .semibold))
            HStack(spacing: 14) {
                ForEach(LibraryStyle.allCases, id: \.self) { style in
                    let isChosen = model.settings.libraryStyle == style
                    Button { model.settings.libraryStyle = style } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            LibrarySketch(style: style)
                                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(isChosen ? 0.95 : 0.12), lineWidth: isChosen ? 2 : 1) }
                            Text(style.title).font(.system(size: 12.5, weight: isChosen ? .semibold : .regular)).foregroundStyle(.white.opacity(isChosen ? 1 : 0.6))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            HStack(spacing: 7) {
                ForEach(AppIcon.allCases, id: \.self) { icon in
                    let isChosen = model.settings.appIcon == icon
                    Button { model.settings.appIcon = icon } label: {
                        Group { if let image = icon.image { Image(nsImage: image).resizable() } else { Theme.raised } }
                            .frame(width: 34, height: 34).padding(3)
                            .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(isChosen ? .white : .clear, lineWidth: 2) }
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
