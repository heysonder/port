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
    /// Goes up with every change, so that a fade that has been overtaken doesn't finish the old way.
    private var colorChange = 0
    private var showsColors = false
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
        let plays = isInFront && wantsMusic
        SetupMusic.shared.play(plays, fadingOver: plays ? 3 : window == nil ? 2.5 : 0.8)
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
}

/// Harbor, the music of the setup pages, and how strong its notes are at each moment, for the bars on the button.
@MainActor @Observable
final class SetupMusic {
    static let shared = SetupMusic()
    private(set) var isPlaying = false
    @ObservationIgnored private var player: AVAudioPlayer?
    /// Goes up with every change, so that a fade that has been overtaken doesn't stop the player.
    @ObservationIgnored private var change = 0

    /// Four bands of the music, lowest first, `perSecond` times a second, a byte each. Measured from the piece itself.
    @ObservationIgnored private lazy var levels = Bundle.main.url(forResource: "music-harbor", withExtension: "levels").flatMap { try? Data(contentsOf: $0) } ?? Data()
    static let bands = 4
    private static let perSecond = 20.0

    func play(_ plays: Bool, fadingOver fade: Double) {
        guard plays != isPlaying else { return }
        isPlaying = plays
        change += 1
        let change = change
        if plays {
            if player == nil, let file = Bundle.main.url(forResource: "music-harbor", withExtension: "mp3") {
                player = try? AVAudioPlayer(contentsOf: file)
                player?.numberOfLoops = -1   // it begins and ends in silence, so there is no seam to hear
                player?.volume = 0
            }
            player?.play()
            player?.setVolume(1, fadeDuration: fade)
        } else {
            player?.setVolume(0, fadeDuration: fade)
            Task {
                try? await Task.sleep(for: .seconds(fade + 0.1))
                if self.change == change { player?.pause() }
            }
        }
    }

    /// How strong a band is right now, from 0 to 1.
    func level(_ band: Int) -> CGFloat {
        guard isPlaying, let player, levels.count >= Self.bands * 2 else { return 0 }
        let moments = levels.count / Self.bands, time = player.currentTime * Self.perSecond
        let moment = min(moments - 1, max(0, Int(time))), next = min(moments - 1, moment + 1), rest = CGFloat(min(1, max(0, time - Double(moment))))
        let strength = { (at: Int) in CGFloat(self.levels[at * Self.bands + band]) / 255 }
        return strength(moment) * (1 - rest) + strength(next) * rest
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

/// Glowing blobs that rise, sink, swell and run into each other, like the wax in a lava lamp, in Iridium's pale colours.
///
/// They are worked out on a small picture that macOS enlarges: there is no detail in a glow, so nothing is lost, and it
/// leaves the processor to setup.
final class BackdropView: NSView {
    private struct Blob {
        /// Where it floats, how far it sways and how big it is, in shares of the screen's width, width and height.
        let x, sway, size: Float
        /// Once up and down, and where in that it starts.
        let seconds, start: Float
        let color: (red: Float, green: Float, blue: Float)
    }

    private static let blue: (Float, Float, Float) = (0.55, 0.85, 0.95), violet: (Float, Float, Float) = (0.72, 0.66, 0.98)
    private static let pink: (Float, Float, Float) = (0.98, 0.72, 0.86), gold: (Float, Float, Float) = (0.98, 0.88, 0.62), mint: (Float, Float, Float) = (0.62, 0.95, 0.78)
    private static let blobs = [
        Blob(x: 0.10, sway: 0.04, size: 0.25, seconds: 47, start: 0.00, color: violet), Blob(x: 0.24, sway: 0.05, size: 0.17, seconds: 34, start: 0.35, color: blue),
        Blob(x: 0.38, sway: 0.05, size: 0.21, seconds: 53, start: 0.70, color: pink), Blob(x: 0.50, sway: 0.04, size: 0.15, seconds: 39, start: 0.15, color: violet),
        Blob(x: 0.62, sway: 0.05, size: 0.24, seconds: 58, start: 0.50, color: blue), Blob(x: 0.76, sway: 0.04, size: 0.18, seconds: 43, start: 0.85, color: pink),
        Blob(x: 0.90, sway: 0.05, size: 0.26, seconds: 51, start: 0.25, color: mint), Blob(x: 0.70, sway: 0.05, size: 0.12, seconds: 31, start: 0.60, color: gold),
    ]
    private static let rows = 120
    /// How much a blob covers at its brightest.
    private static let strength: Float = 0.44

    private var clock: Timer?
    private let opened = CACurrentMediaTime()

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.contentsGravity = .resize
        draw(at: 0)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        clock?.invalidate()
        clock = nil
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let clock = Timer(timeInterval: 1 / 24, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                if self.window?.isVisible == true { self.draw(at: Float(CACurrentMediaTime() - self.opened)) }
            }
        }
        RunLoop.main.add(clock, forMode: .common)   // also while a menu is open or the window is dragged
        self.clock = clock
    }

    func draw(at time: Float) {
        guard bounds.height > 0 else { return }
        let rows = Self.rows, wide = Float(bounds.width / bounds.height), columns = Int(Float(rows) * wide)
        let shapes = Self.blobs.map { blob in
            let turn = 2 * Float.pi * (time / blob.seconds + blob.start), stretch = 1 + 0.22 * sin(turn) * sin(turn)   // drawn out as it moves
            let size = blob.size * (1 + 0.18 * sin(turn * 1.3 + blob.start * 5))
            return (x: (blob.x + blob.sway * sin(turn * 0.7 + blob.start * 9)) * wide, y: 0.5 - 0.62 * cos(turn), area: size * size, stretch: stretch, color: blob.color)
        }
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        pixels.withUnsafeMutableBufferPointer { pixels in
            for row in 0..<rows {
                let y = (Float(row) + 0.5) / Float(rows)
                for column in 0..<columns {
                    let x = (Float(column) + 0.5) / Float(rows)
                    var heat: Float = 0, red: Float = 0, green: Float = 0, blue: Float = 0
                    for shape in shapes {
                        let across = (x - shape.x) * shape.stretch, up = (y - shape.y) / shape.stretch
                        let near = shape.area / (across * across + up * up + shape.area * 0.25), warmth = near * near.squareRoot()
                        heat += warmth
                        red += warmth * shape.color.red
                        green += warmth * shape.color.green
                        blue += warmth * shape.color.blue
                    }
                    // Blobs that are close add up and join. With no edge anywhere, they glow instead of having an outline.
                    let share = heat / (heat + 1.5), cover = min(1, share * share.squareRoot() * 1.3) * Self.strength * 255
                    let place = (row * columns + column) * 4
                    pixels[place] = UInt8(red / heat * cover)
                    pixels[place + 1] = UInt8(green / heat * cover)
                    pixels[place + 2] = UInt8(blue / heat * cover)
                    pixels[place + 3] = UInt8(cover)
                }
            }
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let picture = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                                    shouldInterpolate: true, intent: .defaultIntent) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = picture
        CATransaction.commit()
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

/// Bars that follow the music that is playing (`SetupMusic.level`), and lie flat when it is off.
private struct MusicButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let isOn = model.settings.setupMusic, music = SetupMusic.shared
        Button { withAnimation(.snappy(duration: 0.3)) { model.settings.setupMusic.toggle() } } label: {
            HStack(spacing: 9) {
                TimelineView(.animation(minimumInterval: 1 / 20, paused: !music.isPlaying || reduceMotion)) { _ in
                    HStack(spacing: 2.5) {
                        ForEach(0..<SetupMusic.bands, id: \.self) { band in
                            Capsule().fill(.white.opacity(isOn ? 0.9 : 0.45))
                                .frame(width: 3, height: 3 + 11 * (reduceMotion && music.isPlaying ? 0.5 : music.level(band)))
                        }
                    }
                    .frame(height: 14)
                }
                Text(isOn ? "Music" : "Music Off").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(isOn ? 0.92 : 0.55)).fixedSize()
            }
            .padding(.horizontal, 14).frame(height: 32)
            .background(.white.opacity(isHovered ? 0.12 : 0.03), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { isHovered = over } }
        .help(isOn ? "Turn the music off" : "Turn the music on")
        .accessibilityLabel(isOn ? "Turn the music off" : "Turn the music on")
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
