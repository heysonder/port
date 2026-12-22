import AVFoundation
import SwiftUI

/// What surrounds the window during setup: a see-through sheet of Iridium's colours over everything else on the screen, and
/// quiet music. Both are there only while Port is the app in front, so that switching to something else during the
/// wait gives the Mac back.
@MainActor
final class SetupStage {
    private weak var window: NSWindow?
    private var backdrops: [BackdropWindow] = []
    private var watchers: [NSObjectProtocol] = []
    private var player: AVAudioPlayer?
    /// Goes up with every change, so that a fade that has been overtaken doesn't finish the old way.
    private var colorChange = 0, musicChange = 0
    private var showsColors = false, playsMusic = false
    private var wantsMusic = false

    func begin(around window: NSWindow) {
        guard self.window !== window else { return }
        end()
        self.window = window
        let center = NotificationCenter.default
        let changes: [(Notification.Name, Any?)] = [
            (NSApplication.didBecomeActiveNotification, nil), (NSApplication.didResignActiveNotification, nil),
            (NSWindow.didBecomeKeyNotification, window), (NSWindow.didMiniaturizeNotification, window),
            (NSWindow.didDeminiaturizeNotification, window), (NSWindow.didEnterFullScreenNotification, window),
            (NSWindow.didExitFullScreenNotification, window),
        ]
        watchers = changes.map { name, object in
            center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        }
        watchers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.removeBackdrops(); self?.update() }
        })
        watchers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.end(); self?.removeBackdrops() }   // at once: a window left open keeps Port from quitting
        })
        update()
    }

    func set(music: Bool) {
        wantsMusic = music
        update()
    }

    func end() {
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        window = nil
        update()
    }

    private func update() {
        let isInFront = window.map { NSApp.isActive && $0.isVisible && !$0.isMiniaturized } ?? false
        show(isInFront && window?.styleMask.contains(.fullScreen) == false)
        play(isInFront && wantsMusic)
    }

    // MARK: The colours

    private func show(_ shows: Bool) {
        if shows, let window {
            if backdrops.isEmpty { backdrops = NSScreen.screens.map { BackdropWindow(on: $0, front: window) } }
            backdrops.forEach { $0.order(.below, relativeTo: window.windowNumber) }
        }
        guard shows != showsColors else { return }
        showsColors = shows
        colorChange += 1
        let change = colorChange
        NSAnimationContext.runAnimationGroup { context in
            context.duration = shows ? 1.4 : window == nil ? 1.2 : 0.35   // out of the way quickly for another app
            backdrops.forEach { $0.animator().alphaValue = shows ? 1 : 0 }
        } completionHandler: {   // holds on to the stage until its windows are gone
            MainActor.assumeIsolated {
                guard self.colorChange == change, !shows else { return }
                self.removeBackdrops()
            }
        }
    }

    private func removeBackdrops() {
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = []
        showsColors = false
        colorChange += 1
    }

    // MARK: The music

    private func play(_ plays: Bool) {
        guard plays != playsMusic else { return }
        playsMusic = plays
        musicChange += 1
        let change = musicChange
        if plays {
            if player == nil, let file = Bundle.main.url(forResource: "music-harbor", withExtension: "mp3") {
                player = try? AVAudioPlayer(contentsOf: file)
                player?.numberOfLoops = -1   // it begins and ends in silence, so there is no seam to hear
                player?.volume = 0
            }
            player?.play()
            player?.setVolume(1, fadeDuration: 3)
        } else {
            let fade = window == nil ? 2.5 : 0.8
            player?.setVolume(0, fadeDuration: fade)
            Task {   // holds on to the stage until the last note has faded
                try? await Task.sleep(for: .seconds(fade + 0.1))
                if musicChange == change { player?.pause() }
            }
        }
    }
}

/// A see-through sheet over one screen: the desktop and every other app show through as a blur, tinted by the
/// colours. Nothing is hidden or moved, so all of it is as it was once the sheet has faded. It takes clicks, so that they don't land on whatever is hidden behind it, and
/// answers them by keeping Port's window in front.
private final class BackdropWindow: NSWindow {
    private weak var front: NSWindow?

    init(on screen: NSScreen, front: NSWindow) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        self.front = front
        isReleasedWhenClosed = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        alphaValue = 0
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.ignoresCycle, .stationary]
        setAccessibilityElement(false)
        let whole = NSRect(origin: .zero, size: screen.frame.size)
        let blur = NSVisualEffectView(frame: whole)
        (blur.material, blur.blendingMode, blur.state) = (.fullScreenUI, .behindWindow, .active)
        blur.appearance = NSAppearance(named: .darkAqua)
        let tint = BackdropView(frame: whole)
        tint.show(ground: 0.22, light: 0.5)
        blur.addSubview(tint)
        contentView = blur
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }   // under the menu bar too

    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if event.type == .leftMouseDown || event.type == .rightMouseDown { front?.makeKeyAndOrderFront(nil) }
    }
}

/// Large soft lights drifting over a dark ground. They are layers moved by macOS itself, so they cost Port nothing
/// while setup needs the processor.
final class BackdropView: NSView {
    /// Iridium's pale rainbow (`Iridium.rainbow`), a little deeper, over a dark violet ground.
    static let colors = [NSColor(srgbRed: 0.06, green: 0.05, blue: 0.11, alpha: 1), NSColor(srgbRed: 0.42, green: 0.78, blue: 0.92, alpha: 1),
                         NSColor(srgbRed: 0.62, green: 0.53, blue: 0.97, alpha: 1), NSColor(srgbRed: 0.97, green: 0.60, blue: 0.79, alpha: 1),
                         NSColor(srgbRed: 0.97, green: 0.82, blue: 0.52, alpha: 1), NSColor(srgbRed: 0.48, green: 0.90, blue: 0.70, alpha: 1)]

    /// Where each light is, where it drifts to, how wide it is as a share of the screen's longer side, and how long it takes.
    private static let lights: [(from: CGPoint, to: CGPoint, size: CGFloat, seconds: Double)] = [
        (CGPoint(x: 0.12, y: 0.78), CGPoint(x: 0.34, y: 0.92), 1.05, 23), (CGPoint(x: 0.85, y: 0.85), CGPoint(x: 0.64, y: 0.70), 1.10, 29),
        (CGPoint(x: 0.92, y: 0.10), CGPoint(x: 0.74, y: 0.24), 0.80, 26), (CGPoint(x: 0.58, y: 0.02), CGPoint(x: 0.40, y: 0.20), 0.95, 31),
        (CGPoint(x: 0.05, y: 0.12), CGPoint(x: 0.22, y: 0.30), 0.90, 19),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    /// - Parameter ground: how much of what is behind the dark ground covers, up to all of it.
    /// - Parameter light: how strong the middle of each light is.
    func show(ground: CGFloat, light strength: CGFloat) {
        guard let layer else { return }
        let colors = Self.colors
        layer.backgroundColor = colors[0].withAlphaComponent(ground).cgColor
        layer.masksToBounds = true
        layer.sublayers = zip(Self.lights, colors.dropFirst()).map { light, color in
            let side = max(bounds.width, bounds.height) * light.size, glow = CAGradientLayer()
            let place = { (point: CGPoint) in CGPoint(x: point.x * self.bounds.width, y: point.y * self.bounds.height) }
            glow.type = .radial
            (glow.startPoint, glow.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            // Eased towards the edge: an even fade to nothing shows as a ring.
            glow.colors = [1, 0.73, 0.38, 0.12, 0].map { color.withAlphaComponent($0 * strength).cgColor }
            glow.locations = [0, 0.25, 0.5, 0.78, 1]
            glow.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            glow.position = place(light.from)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let drift = CABasicAnimation(keyPath: "position")
                (drift.fromValue, drift.toValue) = (NSValue(point: place(light.from)), NSValue(point: place(light.to)))
                drift.duration = light.seconds
                drift.autoreverses = true
                drift.repeatCount = .infinity
                drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                glow.add(drift, forKey: "drift")
            }
            return glow
        }
    }
}

/// Puts the stage around the window that the setup pages are in, for as long as they are there.
private struct StageAnchor: NSViewRepresentable {
    let music: Bool

    final class Anchor: NSView {
        let stage = SetupStage()
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { stage.begin(around: window) } else { stage.end() }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) { view.stage.set(music: music) }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.stage.end() }
}

struct StagedSetup: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let hasFailed = model.setup.failure != nil && !model.setup.isOnScreen
        content
            .overlay(alignment: .bottomTrailing) { MusicButton().padding(24) }
            .background { StageAnchor(music: model.settings.setupMusic && !hasFailed) }
            .onChange(of: hasFailed) { _, failed in if failed, model.settings.problemSound { Sounds.play(Sounds.problem) } }
    }
}

/// Bars that move with the music, in Iridium's colours, and lie flat when it is off.
private struct MusicButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let isOn = model.settings.setupMusic
        Button { withAnimation(.snappy(duration: 0.3)) { model.settings.setupMusic.toggle() } } label: {
            HStack(spacing: 9) {
                HStack(spacing: 2.5) {
                    ForEach(0..<4, id: \.self) { MusicBar(place: $0, moves: isOn && !reduceMotion, isOn: isOn) }
                }
                .frame(height: 14)
                Text(isOn ? "Music" : "Music Off").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(isOn ? 0.92 : 0.55)).fixedSize()
            }
            .padding(.horizontal, 14).frame(height: 32)
            .background(.white.opacity(isHovered ? 0.10 : 0.02), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(isHovered ? 0.28 : 0.16), lineWidth: 1) }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { isHovered = over } }
        .help(isOn ? "Turn the music off" : "Turn the music on")
        .accessibilityLabel(isOn ? "Turn the music off" : "Turn the music on")
    }
}

private struct MusicBar: View {
    let place: Int
    let moves: Bool
    let isOn: Bool
    private static let low: [CGFloat] = [0.35, 0.55, 0.30, 0.45], high: [CGFloat] = [0.80, 1, 0.70, 0.90], seconds = [1.1, 1.5, 1.3, 1.7]

    var body: some View {
        if moves {
            // Slow, as the music is. The whole-height bar is scaled, so nothing is laid out again as it moves.
            bar.phaseAnimator([false, true]) { bar, isHigh in
                bar.scaleEffect(y: isHigh ? Self.high[place] : Self.low[place])
            } animation: { _ in .easeInOut(duration: Self.seconds[place]) }
        } else {
            bar.scaleEffect(y: isOn ? Self.high[place] * 0.8 : 0.2)
        }
    }

    private var bar: some View {
        Capsule().fill(isOn ? Iridium.rainbow[place] : .white.opacity(0.45)).frame(width: 3, height: 14)
    }
}

/// Coming into focus, as pictures do when they have loaded (`Picture`).
private struct Focus: ViewModifier {
    let blur: CGFloat
    func body(content: Content) -> some View { content.blur(radius: blur).opacity(blur > 0 ? 0 : 1) }
}

extension AnyTransition {
    static var focus: AnyTransition { .modifier(active: Focus(blur: 20), identity: Focus(blur: 0)) }
}
