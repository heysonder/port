import AVFoundation
import SwiftUI

/// What surrounds the window during setup: a see-through sheet of slow colours over everything else on the screen, and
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
    private var colors = BackdropView.sea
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

    func set(colors: [NSColor], music: Bool) {
        wantsMusic = music
        if colors != self.colors {
            self.colors = colors
            backdrops.forEach { $0.show(colors) }
        }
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
            if backdrops.isEmpty { backdrops = NSScreen.screens.map { BackdropWindow(on: $0, colors: colors, front: window) } }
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
    private let tint = BackdropView(frame: .zero)

    func show(_ colors: [NSColor]) { tint.show(colors, ground: 0.5) }

    init(on screen: NSScreen, colors: [NSColor], front: NSWindow) {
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
        tint.frame = whole
        tint.autoresizingMask = [.width, .height]
        blur.addSubview(tint)
        contentView = blur
        show(colors)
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
    /// The harbour at dusk: deep water, with the last of the sun on it.
    static let sea = [NSColor(srgbRed: 0.02, green: 0.07, blue: 0.13, alpha: 1), NSColor(srgbRed: 0.04, green: 0.42, blue: 0.56, alpha: 1),
                      NSColor(srgbRed: 0.10, green: 0.24, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.93, green: 0.49, blue: 0.33, alpha: 1),
                      NSColor(srgbRed: 0.45, green: 0.23, blue: 0.56, alpha: 1), NSColor(srgbRed: 0.10, green: 0.60, blue: 0.62, alpha: 1)]
    /// Iridium 27's pale rainbow, turned down to a ground that the window stands out from.
    static let iridium = [NSColor(srgbRed: 0.07, green: 0.06, blue: 0.12, alpha: 1), NSColor(srgbRed: 0.33, green: 0.62, blue: 0.76, alpha: 1),
                          NSColor(srgbRed: 0.48, green: 0.40, blue: 0.82, alpha: 1), NSColor(srgbRed: 0.82, green: 0.48, blue: 0.66, alpha: 1),
                          NSColor(srgbRed: 0.80, green: 0.66, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.36, green: 0.72, blue: 0.58, alpha: 1)]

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
    func show(_ colors: [NSColor], ground: CGFloat = 1) {
        guard let layer, colors.count > Self.lights.count else { return }
        layer.backgroundColor = colors[0].withAlphaComponent(ground).cgColor
        layer.masksToBounds = true
        layer.sublayers = zip(Self.lights, colors.dropFirst()).map { light, color in
            let side = max(bounds.width, bounds.height) * light.size, glow = CAGradientLayer()
            let place = { (point: CGPoint) in CGPoint(x: point.x * self.bounds.width, y: point.y * self.bounds.height) }
            glow.type = .radial
            (glow.startPoint, glow.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            // Eased towards the edge: an even fade to nothing shows as a ring.
            glow.colors = (ground < 1 ? [0.70, 0.50, 0.26, 0.08, 0] : [0.85, 0.62, 0.32, 0.10, 0]).map { color.withAlphaComponent($0).cgColor }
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
    let colors: [NSColor]
    let music: Bool

    final class Anchor: NSView {
        let stage = SetupStage()
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { stage.begin(around: window) } else { stage.end() }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) { view.stage.set(colors: colors, music: music) }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.stage.end() }
}

struct StagedSetup: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let hasFailed = model.setup.failure != nil && !model.setup.isOnScreen
        content
            .overlay(alignment: .bottomTrailing) { MusicButton().padding(24) }
            .background {
                StageAnchor(colors: model.engineInUse == .iridium27 ? BackdropView.iridium : BackdropView.sea,
                            music: model.settings.setupMusic && !hasFailed)
            }
            .onChange(of: hasFailed) { _, failed in if failed, model.settings.problemSound { Sounds.play(Sounds.problem) } }
    }
}

private struct MusicButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isOn = model.settings.setupMusic
        Button { model.settings.setupMusic.toggle() } label: {
            Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.8)).frame(width: 34, height: 34)
                .background(.black.opacity(0.72), in: Circle()).overlay { Circle().strokeBorder(.white.opacity(0.12)) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Turn the music off" : "Turn the music on")
        .accessibilityLabel(isOn ? "Turn the music off" : "Turn the music on")
    }
}
