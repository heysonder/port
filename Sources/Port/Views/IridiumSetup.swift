import SwiftUI

/// Moving to Iridium 27: what it is, why it is better, what moving means, then the same setup as Port's first run
/// into Iridium 27's own cellar, which ends by bringing everything over from Iridium 26 (`Cellar.moveFromIridium26`).
/// Each page has a picture of its own on the right, not the wall of covers. Only for a move: a first setup with
/// Iridium 27 has the same few pages as one with Iridium 26 (`SetupView`).
struct IridiumSetupView: View {
    @Environment(AppModel.self) private var model
    enum Page: Int { case pitch, how, deal }
    @State private var page = Self.firstPage
    /// For rendering a later page without clicking.
    @MainActor static var firstPage = Page.pitch

    var body: some View {
        let setup = model.setup
        ZStack {   // not a Group, which would give each page a backdrop of its own
            if setup.isOnScreen { progress.transition(.opacity) }
            else if setup.failure != nil { failed.transition(.opacity) }
            else {
                switch page {
                case .pitch: pitch.transition(.pageTurn)
                case .how: how.transition(.pageTurn)
                case .deal: deal.transition(.pageTurn)
                }
            }
        }
        .background { IridiumBackdrop(art: art, isQuiet: setup.isOnScreen).ignoresSafeArea() }
    }

    private var art: IridiumBackdrop.Art {
        if model.setup.isOnScreen || model.setup.failure != nil { return .element }
        switch page {
        case .pitch: return .element
        case .how: return .flows
        case .deal: return .moving
        }
    }

    private func go(_ to: Page) { withAnimation(.smooth(duration: 0.5)) { page = to } }

    /// Out of the story: from Settings nothing has changed, so it just closes; on a move that didn't finish, back to Iridium 26.
    private func stayOnIridium26() {
        withAnimation(.easeOut(duration: 0.3)) {
            if model.engineInUse == .iridium26 { model.cancelEngineSwitch() } else { model.settings.engine = .iridium26 }
        }
    }

    /// The backdrop is drawn once, behind every page, so it carries on as the pages change.
    private var clear: AnyView { AnyView(Color.clear) }

    // MARK: Pages

    private var pitch: some View {
        Opening(title: "Meet\nIridium 27.", detail: "A new engine for Port, built for Apple silicon from the ground up. With Rosetta out of the way, games run faster and the mouse feels like a Mac's.", backdrop: clear, tag: AnyView(RecommendedTag())) {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .top, spacing: 22) {
                    Stat(value: "Up to 20%", caption: "more frames than on Iridium 26, in the games tested", order: 0)
                    Stat(value: "Wine 12", caption: "the newest Wine, running as Apple silicon code", order: 1)
                    Stat(value: "D3DMetal 4", caption: "Apple's newest graphics, with DLSS on MetalFX", order: 2)
                }
                HStack(spacing: 10) {
                    Button("See How") { go(.how) }.buttonStyle(SolidButton())
                    Button("Stay on Iridium 26") { stayOnIridium26() }.buttonStyle(QuietButton(large: true))
                }
            }
        }
    }

    /// Why it matters, on the left; how it works, in the picture.
    private var how: some View {
        Opening(title: "Less in the way\nof your game.", detail: "Iridium 26 has Rosetta translate the game and all of Wine. Iridium 27 translates only the game.", backdrop: clear) {
            VStack(alignment: .leading, spacing: 14) {
                Layer(symbol: "speedometer", title: "More frames", detail: "About 20% more in Counter-Strike 2 and 6–9% more in Deadlock so far, with Wine itself no longer translated.", order: 0)
                Layer(symbol: "computermouse", title: "A mouse that feels like a Mac's", detail: "Wine 12 reads it straight from the hardware.", order: 1)
                Layer(symbol: "sparkles", title: "Apple's newest graphics", detail: "D3DMetal 4, with DLSS through MetalFX.", order: 2)
                Layer(symbol: "play.fill", title: "The same Port", detail: "Same library, same Play button. Only the engine underneath changes.", order: 3)
            }
            HStack(spacing: 10) {
                Button("Next") { go(.deal) }.buttonStyle(SolidButton())
                Button("Back") { go(.pitch) }.buttonStyle(QuietButton(large: true))
            }
        }
    }

    private var deal: some View {
        Opening(title: "It's new.\nHere's the deal.", detail: "Worth knowing before you move.", backdrop: clear) {
            VStack(alignment: .leading, spacing: 14) {
                Layer(symbol: "shippingbox", title: "Everything comes with you", detail: "Your games, saves and Steam sign-in move over in a moment. Games come as clones, taking no extra room. Programs installed outside Steam, like Rockstar's launcher, need installing again.", order: 0)
                Layer(symbol: "archivebox", title: "Iridium 26 stays as a backup", detail: "Kept as it is today. Go back to it, or remove it once you're happy, in Settings > Advanced.", order: 1)
                Layer(symbol: "hammer", title: "One thing is missing", detail: "Its games don't show in the Games app yet.", order: 2)
                Layer(symbol: "exclamationmark.triangle", title: "Tried on few games", detail: "Counter-Strike 2, Deadlock and Team Fortress 2 run well. Others may not start, or may close by themselves.", order: 3, isWarning: true)
            }
            SwitchButtons(change: .toIridium27, title: "Move to Iridium 27", anywayTitle: "Move Anyway",
                          start: { model.engineInUse == .iridium27 ? model.setup.start() : model.switchEngine(.toIridium27) },
                          back: AnyView(Button("Back") { go(.how) }.buttonStyle(QuietButton(large: true))))
        }
    }

    private var progress: some View {
        let setup = model.setup, shown = setup.isComplete && !setup.isRunning ? 1 : setup.shown
        return Opening(title: "Moving to\nIridium 27.", detail: "Your games, saves and sign-in come along. Iridium 26 stays as it is, as a backup. It takes a few minutes.", backdrop: clear) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(Iridium.sheen).frame(width: max(4, geometry.size.width * shown))
                    }
                }
                .frame(height: 4)
                .animation(.linear(duration: 0.25), value: shown)
                HStack {
                    Text(shown == 1 ? "Ready" : setup.current?.title ?? "")
                    Spacer()
                    Text("\(Int(shown * 100))%").monospacedDigit()
                }
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.dim)
            }
        }
        .overlay(alignment: .bottomLeading) {
            SetupNotes(showsTips: true, heading: "About Iridium", tips: Iridium.facts).padding(.leading, 56).padding(.bottom, 40)
        }
    }

    private var failed: some View {
        Opening(title: "The move\ndidn't finish.", detail: "Trying again carries on from where it stopped. Iridium 26 is just as it was.", backdrop: clear) {
            Text(model.setup.failure ?? "").font(.system(size: 12.5)).foregroundStyle(Color.red.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Try Again") { model.setup.start() }.buttonStyle(SolidButton())
                Button("Show Log") { model.reveal(Paths.logs.appendingPathComponent("setup.log")) }.buttonStyle(QuietButton(large: true))
                Button("Stay on Iridium 26") { stayOnIridium26() }.buttonStyle(QuietButton(large: true))
            }
        }
    }
}

/// "Go Back to Iridium 26…" from Settings: what going back means, before it happens.
struct IridiumFarewellView: View {
    @Environment(AppModel.self) private var model
    @State private var removes = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_REMOVES"] != nil   // ticked, for snapshots

    /// The day of the move, from the marker the move left.
    private var movedOn: String? {
        let marker = Paths.cellar(for: .iridium27).appendingPathComponent(".port-moved")
        let old = Paths.cellar(for: .iridium27).appendingPathComponent(".port-games-brought")
        let date = [marker, old].lazy.compactMap { (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }.first
        return date?.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        let backup = model.hasIridium26Backup
        Opening(title: backup ? "Go back to\nIridium 26?" : "Switch to\nIridium 26?",
                detail: backup ? "Port goes back to your Iridium 26 backup, as it was on the day you moved\(movedOn.map { ", \($0)" } ?? "")."
                               : "There is no Iridium 26 backup on this Mac, so Port sets Iridium 26 up fresh: you sign in again, and games download again.",
                backdrop: AnyView(Color.clear)) {
            VStack(alignment: .leading, spacing: 14) {
                if backup {
                    Layer(symbol: "clock.arrow.circlepath", title: "Back to the day you moved", detail: "Games installed and progress saved since then are only on Iridium 27, unless Steam Cloud has them.", order: 0)
                }
                Layer(symbol: "stop.circle", title: "Iridium 27's Steam stops", detail: model.states.isEmpty ? "Then everything you see comes from Iridium 26." : "Once you quit your game. Then everything you see comes from Iridium 26.", order: 1)
            }
            CheckRow(isOn: $removes, title: "Also remove Iridium 27's Steam",
                     detail: backup ? "Its Steam folder, and anything installed or saved there since the move. You can move again later."
                                    : "Its Steam folder, with the games installed and saved there. You can move to Iridium 27 again later.")
            SwitchButtons(change: .toIridium26(removing: removes), title: backup ? "Go Back to Iridium 26" : "Switch to Iridium 26", anywayTitle: backup ? "Go Back Anyway" : "Switch Anyway",
                          start: { withAnimation(.smooth(duration: 0.4)) { model.switchEngine(.toIridium26(removing: removes)) } },
                          back: AnyView(Button("Stay on Iridium 27") { withAnimation(.smooth(duration: 0.4)) { model.cancelEngineSwitch() } }.buttonStyle(QuietButton(large: true))))
        }
        .background { IridiumBackdrop(art: .goingBack).ignoresSafeArea() }
    }
}

/// The last buttons of the move and of going back, which know what stands in the way: an open game has to be quit
/// first; a game Steam is updating is waited for, unless the user goes anyway; once confirmed, Steam is being stopped.
private struct SwitchButtons: View {
    @Environment(AppModel.self) private var model
    let change: AppModel.EngineSwitch
    let title: String
    let anywayTitle: String
    let start: () -> Void
    let back: AnyView

    private var isWaiting: Bool {
        switch (model.waitingSwitch, change) {
        case (.toIridium27, .toIridium27), (.toIridium26, .toIridium26): true
        default: false
        }
    }

    /// Confirmed, and Port is stopping the old engine's Steam to change over.
    private var isSwitching: Bool { model.wantedEngine != model.engineInUse }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let note {
                HStack(spacing: 8) {
                    if isWaiting || isSwitching { ProgressView().controlSize(.small) }
                    else { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                    Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity)
            }
            HStack(spacing: 10) {
                if isWaiting {
                    Button(anywayTitle) { model.switchEngine(change, anyway: true) }.buttonStyle(SolidButton())
                    Button("Don't Wait") { model.stopWaitingToSwitch() }.buttonStyle(QuietButton(large: true))
                } else {
                    Button(title, action: start).buttonStyle(SolidButton()).disabled(!model.openGameNames.isEmpty || isSwitching)
                    back
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: note)
    }

    private var note: String? {
        let open = model.openGameNames, updating = model.updatingNames
        if !open.isEmpty { return "Quit \(open.formatted(.list(type: .and))) first. Nothing moves while a game is open." }
        if isWaiting {
            return updating.isEmpty ? "Waiting for Steam…"
                : "Waiting for \(updating.formatted(.list(type: .and)))'s update to finish. Going anyway stops it; it carries on next time."
        }
        if isSwitching { return "Closing Steam…" }
        return nil
    }
}

/// A choice on one of these pages: a tick in a tile the size of the pages' symbols, the words beside it on the same
/// lines as theirs.
private struct CheckRow: View {
    @Binding var isOn: Bool
    let title: String
    let detail: String

    var body: some View {
        Button { withAnimation(.smooth(duration: 0.2)) { isOn.toggle() } } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.raised))
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(isOn ? 0 : 0.14))
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.black.opacity(0.8))
                        .scaleEffect(isOn ? 1 : 0.5).opacity(isOn ? 1 : 0)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

private extension AnyTransition {
    /// In from the right, out to the left, as one page of a story follows another.
    static var pageTurn: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 28)), removal: .opacity.combined(with: .offset(x: -28)))
    }
}

/// Iridium's colours: a silver metal that takes on a rainbow in the light. The element is named for Iris, the Greek
/// goddess of the rainbow, because its salts come in so many colours.
enum Iridium {
    static let sheen = LinearGradient(colors: [Color(red: 0.62, green: 0.86, blue: 0.95), Color(red: 0.78, green: 0.72, blue: 0.98), Color(red: 0.97, green: 0.83, blue: 0.9)],
                                      startPoint: .leading, endPoint: .trailing)

    /// The light a sheet of iridium throws back: pale, every colour at once.
    static let rainbow: [Color] = [
        Color(red: 0.55, green: 0.85, blue: 0.95), Color(red: 0.72, green: 0.66, blue: 0.98), Color(red: 0.98, green: 0.72, blue: 0.86),
        Color(red: 0.98, green: 0.88, blue: 0.62), Color(red: 0.62, green: 0.95, blue: 0.78), Color(red: 0.55, green: 0.85, blue: 0.95),
    ]

    /// Iridium 27's icon: the stacked layers. PORT_IRIDIUM_EMBLEM_IMAGE shows another picture instead, to compare one in place.
    @MainActor static let logo: NSImage? = ProcessInfo.processInfo.environment["PORT_IRIDIUM_EMBLEM_IMAGE"].flatMap { NSImage(contentsOfFile: $0) }
        ?? Bundle.main.url(forResource: "iridium-layers", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    /// Shown a line at a time while the move runs.
    static let facts = [
        ("sparkles", "Iridium is named for Iris, the Greek goddess of the rainbow, because its salts come in so many colours."),
        ("cpu", "Iridium 27 is Wine 12 built for Apple silicon. Wine itself needs nothing to translate it."),
        ("shield.lefthalf.filled", "Of all metals, iridium stands up to corrosion best. Even hot acids barely touch it."),
        ("arrow.triangle.swap", "Only the game's own Intel code is translated, by a translator Apple makes, inside the game."),
        ("globe.americas.fill", "A thin layer of iridium in rocks worldwide is how we know an asteroid ended the dinosaurs."),
        ("square.stack.3d.up.fill", "Graphics go through D3DMetal 4, Apple's newest bridge from Direct3D to Metal."),
        ("scalemass.fill", "It's one of the two densest elements. A litre of iridium weighs more than 22 kilograms."),
        ("ruler", "For 130 years the kilogram was a cylinder of platinum and iridium, kept in a vault near Paris."),
        ("antenna.radiowaves.left.and.right", "The Iridium satellite network was named for element 77: the first plan had 77 satellites."),
    ]
}

/// Which version of each picture, for comparing them: `PORT_IRIDIUM_STYLE=emblem=A,flow=B,cards=C`. B, B and B are Port's.
enum IridiumStyle {
    private static let chosen: [String: String] = {
        let text = ProcessInfo.processInfo.environment["PORT_IRIDIUM_STYLE"] ?? ""
        return Dictionary(text.split(separator: ",").compactMap { part -> (String, String)? in
            let pair = part.split(separator: "=")
            return pair.count == 2 ? (String(pair[0]), String(pair[1]).uppercased()) : nil
        }, uniquingKeysWith: { $1 })
    }()
    static var emblem: String { chosen["emblem"] ?? "B" }
    static var flow: String { chosen["flow"] ?? "B" }
    static var cards: String { chosen["cards"] ?? "B" }
    /// For rendering the second flow without waiting.
    static var firstFlow: Int { Int(ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FLOW"] ?? "") ?? 0 }
    /// For pictures of the change halfway: `PORT_SNAPSHOT_FLOW_PROGRESS=0.5`.
    static var flowProgress: Double? { ProcessInfo.processInfo.environment["PORT_SNAPSHOT_FLOW_PROGRESS"].flatMap(Double.init) }
}

/// "Recommended", over the first page.
private struct RecommendedTag: View {
    @State private var isShown = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 10, weight: .semibold))
            Text("Recommended").font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(.black.opacity(0.8))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Iridium.sheen, in: Capsule())
        .opacity(isShown ? 1 : 0).offset(y: isShown ? 0 : -6)
        .onAppear { withAnimation(.smooth(duration: 0.6).delay(0.15)) { isShown = true } }
    }
}

/// A big figure and what it means, standing on its own. They come in one after another.
private struct Stat: View {
    let value: String
    let caption: String
    let order: Int
    @State private var isShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value).font(.system(size: 22, weight: .semibold)).foregroundStyle(Iridium.sheen).lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .opacity(isShown ? 1 : 0).offset(y: isShown ? 0 : 10)
        .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.2).delay(0.25 + Double(order) * 0.12)) { isShown = true } }
    }
}

/// One line of a list, with a symbol. They come in one after another.
private struct Layer: View {
    let symbol: String
    let title: String
    let detail: String
    let order: Int
    var isWarning = false
    @State private var isShown = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isWarning ? AnyShapeStyle(Color.orange) : AnyShapeStyle(Iridium.sheen))
                .frame(width: 30, height: 30)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .opacity(isShown ? 1 : 0).offset(x: isShown ? 0 : 14)
        .onAppear { withAnimation(.smooth(duration: 0.5).delay(0.15 + Double(order) * 0.09)) { isShown = true } }
    }
}

/// Glass, the way macOS draws it: Liquid Glass where there is one, frosted otherwise. No glow around it.
private struct Glass: ViewModifier {
    var radius: CGFloat

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

// MARK: Pictures

/// What the Iridium 27 pages stand on: soft coloured light, and on the right a picture for the page.
struct IridiumBackdrop: View {
    enum Art { case element, flows, moving, goingBack }
    var art = Art.element
    /// Turned down while setup runs.
    var isQuiet = false
    @State private var isShown = false
    @State private var drifts = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            // To the right of the words, which take 56 + 440 points from the left.
            let side = min(320, max(180, (space.size.width - 520) * 0.62))
            let center = CGPoint(x: 496 + (space.size.width - 496) / 2, y: space.size.height / 2)
            ZStack {
                Theme.background
                // The light drifts by moving, not by being drawn again.
                glow(Color(red: 0.35, green: 0.75, blue: 0.9), side: side * 2.4).position(x: center.x + 80, y: center.y - 90)
                    .offset(x: drifts ? -60 : 40, y: drifts ? 30 : -20)
                glow(Color(red: 0.6, green: 0.45, blue: 0.95), side: side * 2.2).position(x: center.x - 120, y: center.y + 60)
                    .offset(x: drifts ? 50 : -30, y: drifts ? -40 : 30)
                glow(Color(red: 0.95, green: 0.6, blue: 0.75), side: side * 1.5).position(x: center.x, y: center.y + 170)
                    .offset(x: drifts ? -30 : 40, y: drifts ? 10 : -20)
                picture(side: side).position(center)
            }
            .opacity(isQuiet ? 0.55 : 1)
            .animation(.easeInOut(duration: 1.2), value: isQuiet)
            .scaleEffect(isShown ? 1 : 0.97).opacity(isShown ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(duration: 1.1, bounce: 0.15)) { isShown = true }
            if !reduceMotion { withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drifts = true } }
        }
    }

    @ViewBuilder private func picture(side: CGFloat) -> some View {
        ZStack {
            switch art {
            case .element: ElementPicture(side: side).transition(.art)
            case .flows: FlowsPicture(side: side).transition(.art)
            case .moving: MovingPicture(side: side, goingBack: false).transition(.art)
            case .goingBack: MovingPicture(side: side, goingBack: true).transition(.art)
            }
        }
        .animation(.smooth(duration: 0.7), value: art)
    }

    private func glow(_ color: Color, side: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [color.opacity(0.16), color.opacity(0)], center: .center, startRadius: 0, endRadius: side / 2))
            .frame(width: side, height: side)
    }
}

private extension AnyTransition {
    static var art: AnyTransition { .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 10)) }
}

/// The element, with rings around it. A: still. B: the rings turn slowly and the colours shift. C: as B, floating.
/// Only transforms move, so nothing is drawn again while it does.
private struct ElementPicture: View {
    let side: CGFloat
    @State private var orbits = false
    @State private var floats = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = IridiumStyle.emblem, ringSide = side * 1.9
        if let candidate = Iridium.logo {
            Image(nsImage: candidate).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: side * 1.05, height: side * 1.05)
        } else {
        ZStack {
            Rings().frame(width: ringSide, height: ringSide).opacity(0.5)
            // An electron on each ring: behind the tile on the far half of its orbit, in front of it on the near half.
            ForEach(Rings.orbits.indices, id: \.self) { index in Electron(orbit: Rings.orbits[index], ringSide: ringSide, isFront: false, turned: orbits) }
            IridiumTile(moves: style != "A")
                .frame(width: side * 0.86, height: side * 0.86)
                .offset(y: style == "C" ? (floats ? -6 : 6) : 0)
            ForEach(Rings.orbits.indices, id: \.self) { index in Electron(orbit: Rings.orbits[index], ringSide: ringSide, isFront: true, turned: orbits) }
        }
        .onAppear {
            guard !reduceMotion else { return }
            orbits = true
            if style == "C" { withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) { floats = true } }
        }
        }
    }
}

/// One electron going round its ring, as in a drawing of an atom. Drawn twice, once behind the tile and once in front:
/// each copy shows only its half of the orbit, fading into the other where the orbit passes beside the tile, so the
/// electron goes round the tile and never across its face. Only rotations move it, so it costs next to nothing.
private struct Electron: View {
    let orbit: Rings.Orbit
    let ringSide: CGFloat
    let isFront: Bool
    let turned: Bool

    var body: some View {
        let radius = ringSide / 2 * orbit.scale, angle = orbit.phase + (turned ? 360 : 0)
        let near: [Gradient.Stop] = [.init(color: .clear, location: 0.46), .init(color: .white, location: 0.54)]
        let far: [Gradient.Stop] = [.init(color: .white, location: 0.46), .init(color: .clear, location: 0.54)]
        Circle()
            .fill(isFront ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.45)))
            .frame(width: isFront ? 5 : 4, height: isFront ? 5 : 4)
            .scaleEffect(x: 1, y: 1 / Rings.flattening)   // undone by the flattening below, so the dot stays round
            .rotationEffect(.degrees(-angle))
            .offset(x: radius)
            .rotationEffect(.degrees(angle))
            .animation(.linear(duration: orbit.period).repeatForever(autoreverses: false), value: turned)
            .frame(width: radius * 2, height: radius * 2)
            .mask(LinearGradient(stops: isFront ? near : far, startPoint: .top, endPoint: .bottom))
            .scaleEffect(x: 1, y: Rings.flattening)
            .rotationEffect(.radians(orbit.tilt))
            .allowsHitTesting(false)
    }
}

/// Thin rings, drawn once. They stay still; electrons go round them.
private struct Rings: View {
    struct Orbit { let scale: CGFloat; let tilt: Double; let period: Double; let phase: Double }
    static let orbits = [Orbit(scale: 1.0, tilt: 0.32, period: 14, phase: 20), Orbit(scale: 0.82, tilt: -0.5, period: 11, phase: 200),
                         Orbit(scale: 0.66, tilt: 1.1, period: 9, phase: 110)]
    /// How much flatter than a circle each ring is, seen from the side.
    static let flattening: CGFloat = 0.34

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for ring in Self.orbits {
                let rx = size.width / 2 * ring.scale, ry = rx * Self.flattening
                let place = CGAffineTransform(rotationAngle: ring.tilt).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
                context.stroke(Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)).applying(place), with: .color(.white.opacity(0.13)), lineWidth: 0.8)
            }
        }
    }
}

/// Iridium 27's mark: the element's square from the periodic table, cast in iridium. A silver tile whose surface
/// shows every colour, with a glass edge. When it moves, only the colour layer turns, under the tile's outline.
struct IridiumTile: View {
    var moves = true
    @State private var turns = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            let s = min(space.size.width, space.size.height)
            let shape = RoundedRectangle(cornerRadius: s * 0.225, style: .continuous)
            ZStack {
                shape.fill(LinearGradient(colors: [Color(white: 0.5), Color(white: 0.24), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottom))
                AngularGradient(colors: Iridium.rainbow, center: .center)
                    .frame(width: s * 1.5, height: s * 1.5)
                    .rotationEffect(.degrees(turns ? 360 : 0))
                    .frame(width: s, height: s)
                    .clipShape(shape)
                    .opacity(0.8).blendMode(.overlay)
                shape.fill(RadialGradient(colors: [.white.opacity(0.3), .white.opacity(0)], center: UnitPoint(x: 0.25, y: 0.0), startRadius: 0, endRadius: s * 0.8))
                shape.fill(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.35)], startPoint: .center, endPoint: .bottom))
                label(s)
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.1), .white.opacity(0.05), .white.opacity(0.4)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(1, s * 0.007))
                shape.inset(by: s * 0.012).strokeBorder(.black.opacity(0.35), lineWidth: max(0.5, s * 0.004))
            }
            .frame(width: s, height: s)
            .compositingGroup()
            .shadow(color: .black.opacity(0.45), radius: s * 0.06, y: s * 0.04)
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .onAppear { if moves, !reduceMotion { withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) { turns = true } } }
    }

    private func label(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text("77").font(.system(size: s * 0.085, weight: .medium)).foregroundStyle(.white.opacity(0.72))
                Spacer()
                Text("27").font(.system(size: s * 0.07, weight: .bold)).foregroundStyle(.black.opacity(0.75))
                    .padding(.horizontal, s * 0.035).padding(.vertical, s * 0.012)
                    .background(Iridium.sheen, in: Capsule())
            }
            Spacer(minLength: 0)
            Text("Ir").font(.system(size: s * 0.44, weight: .semibold)).tracking(-s * 0.01)
                .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                .padding(.bottom, -s * 0.03)
            Text("Iridium").font(.system(size: s * 0.072, weight: .medium)).foregroundStyle(.white.opacity(0.7))
        }
        .padding(s * 0.1)
    }
}

/// How each engine gets from the game to Metal, one at a time: Iridium 26, then Iridium 27, a few seconds each,
/// with dots to pick one. A: a card with the steps one under another. B: the steps as stacked layers.
private struct FlowsPicture: View {
    let side: CGFloat
    @State private var shown = IridiumStyle.firstFlow

    struct Step { let symbol: String; let title: String; let detail: String; var isRosetta = false }
    struct Flow { let name: String; let summary: String; let steps: [Step] }

    static let flows = [
        Flow(name: "Iridium 26", summary: "The game and all of Wine are translated", steps: [
            Step(symbol: "gamecontroller.fill", title: "Your game", detail: "Windows code for Intel"),
            Step(symbol: "arrow.triangle.2.circlepath", title: "Rosetta", detail: "translates the game and Wine", isRosetta: true),
            Step(symbol: "wineglass.fill", title: "Wine", detail: "an Intel build"),
            Step(symbol: "square.stack.3d.up.fill", title: "D3DMetal 3", detail: "Direct3D to Metal"),
        ]),
        Flow(name: "Iridium 27", summary: "Only the game is translated", steps: [
            Step(symbol: "gamecontroller.fill", title: "Your game", detail: "Windows code for Intel"),
            Step(symbol: "arrow.triangle.swap", title: "Apple's translator", detail: "translates only the game"),
            Step(symbol: "wineglass.fill", title: "Wine 12", detail: "runs as Apple silicon code"),
            Step(symbol: "square.stack.3d.up.fill", title: "D3DMetal 4", detail: "Direct3D to Metal, DLSS on MetalFX"),
        ]),
    ]

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// From one engine to the other: the layers move into their new places, or, with motion turned down, fade.
    private var change: Animation {
        if reduceMotion { return .easeInOut(duration: 0.35) }
        return IridiumStyle.flow == "B" ? .linear(duration: 1.3) : .smooth(duration: 0.6)   // B eases each layer itself
    }

    var body: some View {
        VStack(spacing: IridiumStyle.flow == "B" ? 30 : 22) {
            Group {
                if IridiumStyle.flow == "B" {
                    MorphingStack(side: side, progress: IridiumStyle.flowProgress ?? Double(shown))
                } else {
                    ZStack {
                        ForEach(Self.flows.indices, id: \.self) { index in
                            if index == shown {
                                card(Self.flows[index])
                                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 30)), removal: .opacity.combined(with: .offset(x: -30))))
                            }
                        }
                    }
                    .frame(width: side * 1.25, height: side * 1.3)
                }
            }
            .onHover { isHovered = $0 }
            HStack(spacing: 8) {
                ForEach(Self.flows.indices, id: \.self) { index in
                    Button { withAnimation(change) { shown = index } } label: {
                        Capsule().fill(index == shown ? AnyShapeStyle(Iridium.sheen) : AnyShapeStyle(Color.white.opacity(0.25)))
                            .frame(width: index == shown ? 18 : 7, height: 7)
                            .contentShape(Rectangle().inset(by: -6))
                    }
                    .buttonStyle(.plain)
                    .help(Self.flows[index].name)
                }
            }
        }
        .task(id: shown) {   // on to the other one after a while, not while the pointer rests on it; a pick starts the wait again
            try? await Task.sleep(for: .seconds(5))
            while isHovered, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { withAnimation(change) { shown = (shown + 1) % Self.flows.count } }
        }
    }

    private func header(_ flow: Flow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(flow.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(flow.name == "Iridium 27" ? AnyShapeStyle(Iridium.sheen) : AnyShapeStyle(Color.white))
            Text(flow.summary).font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
    }

    private func symbol(_ step: Step) -> some View {
        Image(systemName: step.symbol).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(step.isRosetta ? AnyShapeStyle(Color.orange) : AnyShapeStyle(Iridium.sheen))
            .frame(width: 30, height: 30)
            .background(Theme.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// A: one card, the steps one under another with arrows between.
    private func card(_ flow: Flow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(flow)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(flow.steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 {
                        Image(systemName: "arrow.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint).frame(width: 30)
                    }
                    HStack(spacing: 12) {
                        symbol(step)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.title).font(.system(size: 13, weight: .semibold))
                            Text(step.detail).font(.system(size: 11.5)).foregroundStyle(step.isRosetta ? AnyShapeStyle(Color.orange.opacity(0.85)) : AnyShapeStyle(Theme.dim))
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: side * 1.15, alignment: .leading)
        .modifier(Glass(radius: 24))
    }
}

/// B: the layers of an engine stacked, the game on top. One view for both engines, so going from one to the other moves
/// the layers instead of swapping pictures, one after another: Rosetta, the tray under all of Iridium 26, sinks away;
/// the layers settle into the room it leaves; Wine and D3DMetal change what they say; last, Apple's translator slots
/// in beside the game, the only thing it translates. `progress` runs from 0 (Iridium 26) to 1 (Iridium 27); only
/// positions and opacity follow it. With motion turned down nothing moves, the two simply fade into each other.
private struct MorphingStack: View, Animatable {
    let side: CGFloat
    var progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private let rowHeight: CGFloat = 56, gap: CGFloat = 8, inset: CGFloat = 12, label: CGFloat = 50

    /// How far along one part of the change is, eased at both ends: `part(0.2, 0.7)` is 0 until 20 % and 1 from 70 %.
    private func part(_ start: Double, _ end: Double) -> Double {
        if reduceMotion { return progress }
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    var body: some View {
        let width = min(380, max(290, side * 1.12))
        let stack = rowHeight * 3 + gap * 2
        let move: CGFloat = reduceMotion ? 0 : 1
        let rosetta = part(0, 0.5), settle = part(0.15, 0.7), words = part(0.3, 0.75), translator = part(0.55, 1)
        VStack(alignment: .leading, spacing: 18) {
            fade(words, move: move,
                 old: header("Iridium 26", "The game and all of Wine are translated", lit: false),
                 new: header("Iridium 27", "Only the game is translated", lit: true))
            ZStack(alignment: .top) {
                // Rosetta, under everything.
                HStack(spacing: 12) {
                    symbol("arrow.triangle.2.circlepath", color: .orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Rosetta").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                        Text("translates all of it").font(.system(size: 11.5)).foregroundStyle(Color.orange.opacity(0.7))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, inset * 2).padding(.bottom, 12)
                .frame(width: width + inset * 2, height: stack + inset * 2 + label, alignment: .bottomLeading)
                .background(Color.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.orange.opacity(0.22)) }
                .scaleEffect(1 - 0.05 * rosetta * move, anchor: .bottom)
                .offset(y: 14 * rosetta * move)
                .opacity(1 - rosetta)

                VStack(spacing: gap) {
                    row(symbol: "gamecontroller.fill", title: Text("Your game"), detail: Text("Windows code for Intel"), width: width) {
                        // Apple's translator, beside the game: the one thing it translates.
                        Image(systemName: "arrow.triangle.swap").font(.system(size: 12, weight: .semibold)).foregroundStyle(Iridium.sheen)
                            .frame(width: 30, height: 30)
                            .background(Theme.background.opacity(0.55), in: Circle())
                            .help("Apple's translator")
                            .scaleEffect(0.6 + 0.4 * (move == 0 ? 1 : translator))
                            .offset(x: -14 * (1 - translator) * move)
                            .opacity(translator)
                    }
                    row(symbol: "wineglass.fill",
                        title: fade(words, move: move, old: Text("Wine"), new: Text("Wine 12")),
                        detail: fade(words, move: move, old: Text("an Intel build"), new: Text("runs as Apple silicon code")), width: width) { EmptyView() }
                    row(symbol: "square.stack.3d.up.fill",
                        title: fade(words, move: move, old: Text("D3DMetal 3"), new: Text("D3DMetal 4")),
                        detail: fade(words, move: move, old: Text("Direct3D to Metal"), new: Text("Direct3D to Metal, with DLSS")), width: width) { EmptyView() }
                }
                .padding(.top, inset)
                .offset(y: (label / 3) * settle * move)   // settling into the room Rosetta leaves
            }
            .frame(width: width + inset * 2, height: stack + inset * 2 + label, alignment: .top)
        }
    }

    /// The same place saying one thing or the other: the old words leave upwards, then the new ones rise from below.
    private func fade(_ t: Double, move: CGFloat, old: some View, new: some View) -> some View {
        ZStack(alignment: .leading) {
            // One after the other, never both at once, so the words don't pile up halfway.
            let out = min(1, t * 2), into = max(0, t * 2 - 1)
            old.opacity(1 - out).offset(y: -5 * out * move)
            new.opacity(into).offset(y: 5 * (1 - into) * move)
        }
    }

    private func header(_ name: String, _ summary: String, lit: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 17, weight: .semibold)).foregroundStyle(lit ? AnyShapeStyle(Iridium.sheen) : AnyShapeStyle(Color.white))
            Text(summary).font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        .padding(.leading, 4)
    }

    private func symbol(_ name: String, color: Color? = nil) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(Iridium.sheen))
            .frame(width: 32, height: 32)
            .background(Theme.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func row(symbol name: String, title: some View, detail: some View, width: CGFloat, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 12) {
            symbol(name)
            VStack(alignment: .leading, spacing: 1) {
                title.font(.system(size: 13, weight: .semibold))
                detail.font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(width: width, height: rowHeight)
        .modifier(Glass(radius: 16))
    }
}

/// The posters of the games Iridium 26 has installed, as Port already keeps them; none on a Mac without any.
@MainActor private enum Posters {
    static let images: [NSImage] = {
        let apps = Paths.cellar(for: .iridium26).appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")
        let ids = ((try? FileManager.default.contentsOfDirectory(atPath: apps.path)) ?? []).compactMap { name -> Int? in
            guard name.hasPrefix("appmanifest_"), name.hasSuffix(".acf") else { return nil }
            return Int(name.dropFirst("appmanifest_".count).dropLast(4))
        }
        .filter { $0 != 228980 }   // Steamworks Shared, which has no poster
        // Port's own covers, or the ones Iridium 26's Steam keeps for its library, only read.
        let library = apps.deletingLastPathComponent().appendingPathComponent("appcache/librarycache")
        func steamPoster(_ id: Int) -> URL? {
            let walker = FileManager.default.enumerator(at: library.appendingPathComponent("\(id)"), includingPropertiesForKeys: nil)
            return walker?.lazy.compactMap { $0 as? URL }.first { $0.lastPathComponent == "library_600x900.jpg" }
        }
        return ids.sorted().compactMap { id in (Artwork.cached(for: id) ?? steamPoster(id)).flatMap(NSImage.init(contentsOf:)) }.prefix(3).map { $0 }
    }()
}

/// Moving: Iridium 26's Steam on the left, kept as the backup, and Iridium 27's on the right, with the games going across.
/// A: still, the games already on both. B: the posters glide across once, then stay. C: Iridium 27 in front, the backup
/// behind it. Going back: still, the backup lit. Both cards are laid out on one grid: same size, the badge in the same
/// corner, the posters at the same height, the words on the same lines.
private struct MovingPicture: View {
    let side: CGFloat
    let goingBack: Bool
    /// Looked at once: going back can also mean to an Iridium 26 that was never here.
    private let hasBackup = FileManager.default.fileExists(atPath: Paths.cellar(for: .iridium26).path)
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cardWidth: CGFloat { side * 0.6 }
    private var cardHeight: CGFloat { max(cardWidth * 1.4, 240) }   // tall enough for the posters and words in a small window
    private var gap: CGFloat { side * 0.08 }
    private let inset: CGFloat = 16
    /// The words' room: the title on the same line in both cards, the lines under it free to wrap in a narrow window.
    private let textHeight: CGFloat = 76
    private var posterWidth: CGFloat { min(cardWidth * 0.27, (cardHeight - inset * 2 - 24 - textHeight - 12) / 1.75) }
    private var fanHeight: CGFloat { posterWidth * 1.75 }
    /// The posters sit in the middle of the room between the badge and the words.
    private var fanTop: CGFloat { (inset + 24 + (cardHeight - inset - textHeight - 8)) / 2 - fanHeight / 2 }

    private var old: (String, String, String) { goingBack ? (hasBackup ? ("Your backup", "from the day you moved", "Backup") : ("Set up fresh", "sign in and download again", "Older")) : ("Stays as a backup", "until you remove it", "Backup") }
    private var new: (String, String, String) { goingBack ? ("Stays as it is", "unless you remove its Steam", "Now") : ("Everything comes with you", "games, saves, sign-in", "New") }

    var body: some View {
        let style = goingBack ? "A" : IridiumStyle.cards
        Group {
            if style == "C" {
                ZStack {
                    card(title: "Iridium 26", lines: old, posters: false, lit: false).scaleEffect(0.82)
                        .offset(x: -cardWidth * 0.42, y: -cardHeight * 0.16)
                    card(title: "Iridium 27", lines: new, posters: true, lit: true).offset(x: cardWidth * 0.2, y: cardHeight * 0.06)
                }
            } else {
                HStack(spacing: gap) {
                    card(title: "Iridium 26", lines: old, posters: true, lit: goingBack)

                    card(title: "Iridium 27", lines: new, posters: style == "A", lit: !goingBack)
                        .overlay(alignment: .topLeading) {
                            if style == "B" {   // the copies, leaving Iridium 26's posters and landing where Iridium 27's go
                                fan(dim: false)
                                    .frame(width: cardWidth, height: fanHeight)
                                    .offset(x: arrived ? 0 : -(cardWidth + gap), y: fanTop)
                            }
                        }
                        .zIndex(1)
                }
                .overlay(alignment: .top) {
                    // A dotted, wavy flight path over the gap, from the card things leave to the card they reach.
                    Flight(backwards: goingBack)
                        .frame(width: cardWidth * 0.9 + gap, height: 96)
                        .offset(y: -72)
                        .allowsHitTesting(false)
                }
            }
        }
        .onAppear {
            if style != "B" || reduceMotion { arrived = true }
            else { withAnimation(.spring(duration: 1.4, bounce: 0.12).delay(0.7)) { arrived = true } }
        }
    }

    private func card(title: String, lines: (String, String, String), posters: Bool, lit: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if posters { fan(dim: !lit) } else { slots }
            }
            .frame(width: cardWidth, height: fanHeight)
            .offset(y: fanTop)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(lit ? Color.white : Color.white.opacity(0.75))
                Text(lines.0).font(.system(size: 12, weight: .medium)).foregroundStyle(lit ? Color.white.opacity(0.85) : Theme.dim)
                Text(lines.1).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            }
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            .frame(width: cardWidth - inset * 2, height: textHeight, alignment: .topLeading)
            .offset(x: inset, y: cardHeight - inset - textHeight)
        }
        .frame(width: cardWidth, height: cardHeight, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            Text(lines.2).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(lit ? .black.opacity(0.75) : .white.opacity(0.6))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(lit ? AnyShapeStyle(Iridium.sheen) : AnyShapeStyle(Theme.raised), in: Capsule())
                .padding(.top, inset).padding(.trailing, inset)
        }
        .modifier(Glass(radius: 22))
    }

    /// Where Iridium 27's posters land, before they have.
    private var slots: some View {
        HStack(spacing: posterWidth * 0.14) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: posterWidth * 0.8, height: posterWidth * 1.2)
            }
        }
    }

    /// Three posters fanned out, or plain tiles on a Mac with no games yet.
    private func fan(dim: Bool) -> some View {
        let images = Posters.images, width = posterWidth
        return ZStack {
            ForEach(0..<3, id: \.self) { index in
                Group {
                    if index < images.count {
                        Image(nsImage: images[index]).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack { Theme.raised; Image(systemName: "gamecontroller.fill").font(.system(size: 14)).foregroundStyle(Theme.faint) }
                    }
                }
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                .rotationEffect(.degrees(Double(index - 1) * 9))
                .offset(x: CGFloat(index - 1) * width * 0.55, y: index == 1 ? -4 : 2)
                .zIndex(index == 1 ? 1 : 0)
            }
        }
        .saturation(dim ? 0.6 : 1)
        .opacity(dim ? 0.8 : 1)
    }
}


/// An outlined paper plane on a dotted line, flying from one card to the other with a loop-the-loop over the gap:
/// slow off the card, fast down through the loop, gliding in to land. A short trail follows it.
private struct Flight: View {
    let backwards: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the page appeared: every visit starts with a fresh flight, after a short pause.
    @State private var start = Date()
    private static let duration = 3.2, rest = 1.1, pause = 0.5

    var body: some View {
        GeometryReader { space in
            let path = Self.path(in: space.size, backwards: backwards)
            ZStack(alignment: .topLeading) {
                path.stroke(Color.white.opacity(0.26), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [0.1, 6]))
                TimelineView(.animation(paused: reduceMotion)) { timeline in
                    // Each round: wait, fade in while taking off, fly, land and sit a moment, fade out where it landed.
                    let elapsed = timeline.date.timeIntervalSince(start) - Self.pause
                    let cycle = elapsed < 0 ? -1 : elapsed.truncatingRemainder(dividingBy: Self.duration + Self.rest)
                    let t = reduceMotion ? 0.7 : max(0, min(1, cycle / Self.duration))
                    let at = Self.speed(t)
                    let shown: Double = reduceMotion ? 1 : cycle < 0 ? 0
                        : cycle < Self.duration ? min(1, cycle / 0.35)
                        : max(0, 1 - (cycle - Self.duration - 0.45) / 0.5)
                    ZStack(alignment: .topLeading) {
                        // A contrail: a thin streak behind the plane that tapers and fades, longer the faster it goes.
                        let pace = (Self.speed(min(1, t + 0.01)) - Self.speed(max(0, t - 0.01))) / 0.02
                        let length = min(0.07, max(0.015, 0.035 * pace))
                        ForEach(0..<6, id: \.self) { k in
                            let end = at - length * CGFloat(k) / 6, start = at - length * CGFloat(k + 1) / 6
                            path.trimmedPath(from: max(0, start), to: max(0, end))
                                .stroke(Color.white.opacity(0.42 * (1 - Double(k) / 6)), style: StrokeStyle(lineWidth: 1.3 - CGFloat(k) * 0.18, lineCap: .round))
                        }
                        .opacity(shown)
                        .blur(radius: 3 * (1 - shown))
                        Image(systemName: "paperplane")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Iridium.sheen)
                            .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                            // In and out the way pictures load: from a blur into focus, and back to a blur as it fades,
                            // spreading a little on the way out, so it dissolves rather than pops.
                            .blur(radius: 7 * (1 - shown))
                            .scaleEffect(cycle > Self.duration ? 1 + 0.25 * (1 - shown) : 1)
                            .opacity(shown)
                            .modifier(AlongPath(path: path, progress: at))
                    }
                }
            }
        }
        .onAppear { start = Date() }
    }

    /// How far along the path the plane is at time t (both 0 to 1): it eases off, speeds up down the loop's far side,
    /// and slows to land.
    static func speed(_ t: Double) -> CGFloat {
        let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        return CGFloat(0.35 * t + 0.65 * eased)
    }

    /// Up from the first card, a lopsided doodle of a loop over the gap, a little wiggle, and down onto the second:
    /// drawn as if by hand, so nothing about it is round or even.
    static func path(in size: CGSize, backwards: Bool) -> Path {
        var path = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size.width * x, y: size.height * y) }
        path.move(to: at(0, 0.98))
        path.addCurve(to: at(0.42, 0.56), control1: at(0.07, 0.36), control2: at(0.27, 0.58))        // up off the card
        path.addCurve(to: at(0.6, 0.12), control1: at(0.63, 0.54), control2: at(0.71, 0.22))         // up the far side, leaning
        path.addCurve(to: at(0.38, 0.3), control1: at(0.5, 0.0), control2: at(0.33, 0.08))           // over the top
        path.addCurve(to: at(0.55, 0.64), control1: at(0.43, 0.52), control2: at(0.48, 0.68))        // down, crossing its own line
        path.addCurve(to: at(0.77, 0.47), control1: at(0.63, 0.6), control2: at(0.69, 0.38))         // a little wiggle
        path.addCurve(to: at(1, 0.98), control1: at(0.86, 0.56), control2: at(0.95, 0.7))            // down to land
        return backwards ? path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)) : path
    }
}

/// Puts a view at a point along a path, turned the way the path goes there.
private struct AlongPath: ViewModifier {
    let path: Path
    let progress: CGFloat

    func body(content: Content) -> some View {
        let t = min(max(progress, 0.001), 0.995)
        let here = path.trimmedPath(from: 0, to: t).currentPoint ?? .zero
        let ahead = path.trimmedPath(from: 0, to: min(1, t + 0.005)).currentPoint ?? here
        let angle = atan2(ahead.y - here.y, ahead.x - here.x)
        // The symbol points up and to the right, 45° from the way it flies.
        content
            .rotationEffect(.radians(angle + .pi / 4))
            .position(here)
    }
}
