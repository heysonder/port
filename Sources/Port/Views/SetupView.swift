import SwiftUI

/// First run: a few choices, then one progress bar for the whole setup.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = Self.previewsChoices
    /// The page that asks which engine to set up, when this Mac can have Iridium 27.
    @State private var isPickingEngine = Self.previewsEngines
    @MainActor static var previewsEngines = false
    /// For rendering that page without clicking.
    @MainActor static var previewsChoices = false

    var body: some View {
        let setup = model.setup
        ZStack {   // one view whatever the page, so that what is around the pages carries on as they change
            Group {
                if model.isMovingToIridium27 { IridiumSetupView() }   // from Iridium 26: its own story, and its own picture
                else if setup.isOnScreen { progress }
                else if setup.failure != nil { failed }
                else if isPickingEngine { engines }
                else if isChoosing { choices }
                else { start }
            }
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {   // the covers are drawn once, behind every page
            if !model.isMovingToIridium27 {
                ArtWall().opacity(isQuiet ? 0.3 : 0.9).animation(.easeInOut(duration: 1.2), value: isQuiet)
                    .ignoresSafeArea(edges: [.top, .bottom, .trailing])
            }
        }
    }

    /// Any page but the first turns the covers down.
    private var isQuiet: Bool { model.setup.isOnScreen || model.setup.failure != nil || isPickingEngine || isChoosing }
    private let clear = AnyView(Color.clear)
    private var isOn27: Bool { model.engineInUse == .iridium27 }
    /// Over the title while Iridium 27 is being set up.
    private var engineIcon: AnyView? { isOn27 ? AnyView(PortMeetsIridium(icon: model.settings.appIcon)) : nil }

    /// After Iridium 27 couldn't be set up. If something of it still runs, Port stops that first and changes over then.
    private func useIridium26() {
        model.chooseEngineForSetup(.iridium26)
        if model.engineInUse == .iridium26 { model.setup.start() }
    }

    private var start: some View {
        Opening(title: "Windows Steam,\non your Mac.", detail: "One-time setup. It takes a few minutes.", backdrop: clear) {
            Button("Set Up") {
                pickedEngine = Paths.hasIridium26Steam ? model.engineInUse : .recommended
                withAnimation(.easeOut(duration: 0.5)) { if EngineKind.iridium27IsAvailable { isPickingEngine = true } else { isChoosing = true } }
            }
            .buttonStyle(SolidButton())
        }
    }

    private var choices: some View {
        Opening(title: "Make it yours.", detail: isOn27 ? "You can change all of this later in Settings, and switch to Iridium 26 if a game won't start." : "You can change all of this later in Settings.", backdrop: clear) {
            SetupChoices()
            HStack(spacing: 10) {
                Button("Install") { withAnimation(.easeOut(duration: 0.5)) { model.setup.start() } }.buttonStyle(SolidButton())
                Button("Back") {
                    withAnimation(.easeOut(duration: 0.5)) { isChoosing = false; isPickingEngine = EngineKind.iridium27IsAvailable }
                }
                .buttonStyle(QuietButton(large: true))
            }
        }
    }

    @State private var pickedEngine = EngineKind.recommended

    private var engines: some View {
        Opening(title: "Pick an engine.", detail: "What runs your games. You can switch later in Settings.", backdrop: clear) {
            HStack(alignment: .top, spacing: 14) {
                engineCard(.iridium27, badge: EngineKind.recommended == .iridium27 ? "Recommended" : "New",
                           lines: [("cpu", "Built for Apple silicon, no Rosetta"), ("bolt.fill", "Up to 20% more frames"),
                                   ("exclamationmark.triangle.fill", "Some games may not start yet")])
                engineCard(.iridium26, badge: EngineKind.recommended == .iridium26 ? "Recommended" : "Classic",
                           lines: [("checkmark.circle.fill", "Runs the most games"), ("slider.horizontal.3", "Every Port feature"),
                                   ("arrow.triangle.2.circlepath", "Translated by Rosetta")])
            }
            HStack(spacing: 10) {
                Button("Continue") {
                    withAnimation(.easeOut(duration: 0.5)) {
                        model.chooseEngineForSetup(pickedEngine)
                        isPickingEngine = false
                        isChoosing = true
                    }
                }
                .buttonStyle(SolidButton())
                Button("Back") { withAnimation(.easeOut(duration: 0.5)) { isPickingEngine = false } }.buttonStyle(QuietButton(large: true))
            }
        }
    }

    private func engineCard(_ kind: EngineKind, badge: String, lines: [(symbol: String, text: String)]) -> some View {
        let isChosen = pickedEngine == kind, isNew = kind == .iridium27
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { withAnimation(.snappy(duration: 0.25)) { pickedEngine = kind } } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(badge).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5)).fixedSize()
                    Spacer(minLength: 0)
                    if isChosen, isNew {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(.clear)
                            .overlay { PastelSweep().mask { Image(systemName: "checkmark.circle.fill").font(.system(size: 16)) } }
                    } else {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.system(size: 16))
                            .foregroundStyle(.white.opacity(isChosen ? 1 : 0.35))
                    }
                }
                HStack(spacing: 8) {
                    if isNew { IridiumIcon(side: 26); Text("Iridium 27").foregroundStyle(Iridium.sheen) } else { Text("Iridium 26") }
                }
                .font(.system(size: 18, weight: .bold)).lineLimit(1).fixedSize()
                .frame(height: 26)   // the same with an icon and without
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(lines, id: \.text) { line in
                        HStack(spacing: 8) {
                            Image(systemName: line.symbol).font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(line.symbol.hasPrefix("exclamation") ? 0.5 : 0.8)).frame(width: 16)
                            Text(line.text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                    }
                }
                .padding(.top, 2)
            }
            .padding(18)
            .frame(width: 270, alignment: .topLeading)
            .modifier(EngineGlass(isChosen: isChosen, shape: shape))
            .overlay {
                if isChosen {
                    if isNew { PastelSweep().mask { shape.strokeBorder(lineWidth: 2) } } else { shape.strokeBorder(.white.opacity(0.9), lineWidth: 2) }
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var progress: some View {
        let setup = model.setup, shown = setup.isComplete && !setup.isRunning ? 1 : setup.shown
        return Opening(title: "Windows Steam,\non your Mac.", detail: "One-time setup. It takes a few minutes.", backdrop: clear, tag: engineIcon) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(isOn27 ? AnyShapeStyle(Iridium.sheen) : AnyShapeStyle(.white)).frame(width: max(4, geometry.size.width * shown))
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
        }
        .overlay(alignment: .bottomLeading) { SetupNotes(showsTips: true).padding(.leading, 56).padding(.bottom, 40) }
    }

    private var failed: some View {
        Opening(title: "Setup\ndidn't finish.", detail: "Trying again carries on from where it stopped.", backdrop: clear, tag: engineIcon) {
            Text(model.setup.failure ?? "").font(.system(size: 12.5)).foregroundStyle(Color.red.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Try Again") { model.setup.start() }.buttonStyle(SolidButton())
                Button("Show Log") { model.reveal(Paths.logs.appendingPathComponent("setup.log")) }.buttonStyle(QuietButton(large: true))
                if isOn27 { Button("Use Iridium 26 Instead") { useIridium26() }.buttonStyle(QuietButton(large: true)) }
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
                                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(isChosen ? 0.95 : 0), lineWidth: 2) }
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
                if model.engineInUse == .iridium26 {   // Iridium 27's games stay out of the Games app
                    choice("Show games in Spotlight and the Games app", $model.settings.showInGamesApp)
                }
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

/// Iridium 27's icon, small.
private struct IridiumIcon: View {
    let side: CGFloat

    var body: some View {
        if let logo = Iridium.logo {
            Image(nsImage: logo).resizable().interpolation(.high).frame(width: side, height: side).accessibilityHidden(true)
        }
    }
}

/// Port's icon, as it was chosen, and an arrow to Iridium 27's.
private struct PortMeetsIridium: View {
    let icon: AppIcon

    var body: some View {
        HStack(spacing: 14) {
            IconTile(icon: icon, side: 56).padding(-4)   // without its room for the ring of a chosen one
            PixelArrow()
            IridiumIcon(side: 56)
        }
        .accessibilityHidden(true)
    }
}

/// An arrow of square pixels, like Iridium's icon, in its pale colours. A glint runs through it, a column at a time.
private struct PixelArrow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let rows = ["......#...", ".......#..", "........#.", "##########", "........#.", ".......#..", "......#..."].map(Array.init)
    private static let pixel: CGFloat = 2.5
    /// The columns, and the pause before the next glint.
    private static let steps = 10 + 9

    var body: some View {
        let width = CGFloat(Self.rows[0].count) * Self.pixel, height = CGFloat(Self.rows.count) * Self.pixel
        TimelineView(.animation(minimumInterval: 0.08, paused: reduceMotion)) { time in
            let glint = reduceMotion ? nil : Int(time.date.timeIntervalSinceReferenceDate / 0.08) % Self.steps
            Iridium.sheen.mask {
                Canvas { context, _ in
                    for (y, row) in Self.rows.enumerated() {
                        for (x, mark) in row.enumerated() where mark == "#" {
                            let behind = glint.map { $0 - x } ?? 0
                            let light = (0...3).contains(behind) ? 1 - Double(behind) * 0.12 : 0.6
                            context.fill(Path(CGRect(x: CGFloat(x) * Self.pixel, y: CGFloat(y) * Self.pixel, width: Self.pixel, height: Self.pixel)),
                                         with: .color(.white.opacity(light)))
                        }
                    }
                }
            }
        }
        .frame(width: width, height: height)
    }
}

/// The card's own fill, brighter for the one chosen.
private struct EngineGlass: ViewModifier {
    let isChosen: Bool
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        content.background(.white.opacity(isChosen ? 0.12 : 0.07), in: shape)
    }
}

/// Iridium's pale rainbow, turning slowly: the edge and the check of Iridium 27's card while it is chosen.
private struct PastelSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let turn = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6
            AngularGradient(colors: Iridium.rainbow, center: .center, angle: .degrees(turn * 360))
        }
    }
}
