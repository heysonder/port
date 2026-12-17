import AppKit

/// Asks the screen for its full refresh rate while something is being scrolled, and for a moment after. Left to
/// itself a ProMotion display can settle on a lower rate, which makes a scroll look coarse.
@MainActor
final class ScrollPace: NSObject {
    static let shared = ScrollPace()
    private weak var window: NSWindow?
    private var link: CADisplayLink?
    private var lastEvent = 0.0

    // With `defaults write <Port's bundle ID> logScrolling -bool YES`, each scroll's timing goes to scroll.log.
    private let isLogging = UserDefaults.standard.bool(forKey: "logScrolling")
    private var frames: [Double] = [], events: [Double] = [], lastFrame = 0.0

    func scrolled(in window: NSWindow) {
        let now = CACurrentMediaTime()
        if isLogging { events.append(now) }
        lastEvent = now
        guard link == nil || self.window !== window else { return }
        link?.invalidate()
        self.window = window
        let fastest = Float(window.screen?.maximumFramesPerSecond ?? 60)
        let link = window.displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, fastest), maximum: fastest, preferred: fastest)
        link.add(to: .main, forMode: .common)
        self.link = link
        lastFrame = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        if isLogging {
            if lastFrame > 0 { frames.append((link.timestamp - lastFrame) * 1000) }
            lastFrame = link.timestamp
        }
        guard CACurrentMediaTime() - lastEvent > 0.6 else { return }
        link.invalidate()
        self.link = nil
        if isLogging { writeLog() }
    }

    private func writeLog() {
        defer { (frames, events) = ([], []) }
        guard frames.count > 20, events.count > 5 else { return }
        let gaps = zip(events.dropFirst(), events).map { ($0 - $1) * 1000 }.sorted(), sorted = frames.sorted()
        let line = String(format: "%@  frames %d  fps %.0f  p95 %.1f  worst %.1f ms  late %d  |  events %d  median gap %.1f  p95 %.1f ms\n",
                          Date().formatted(date: .omitted, time: .standard), frames.count, 1000 * Double(frames.count) / frames.reduce(0, +),
                          sorted[sorted.count * 95 / 100], sorted.last!, frames.filter { $0 > 12 }.count,
                          events.count, gaps[gaps.count / 2], gaps[gaps.count * 95 / 100])
        let file = Paths.home.appendingPathComponent("Logs/scroll.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
