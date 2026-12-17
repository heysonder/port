import AppKit

/// Smooth scrolling. A trackpad says where the fingers are about 60 times a second, half as often as a ProMotion
/// display draws. This moves the page on every frame, easing towards the latest place, so it trails the fingers a
/// little and stops softly.
@MainActor
final class ScrollGlide: NSObject {
    static let shared = ScrollGlide()
    static var isOn = false

    /// How closely the page follows. It trails by about two of these, as a fraction of a second.
    private static let pull = 26.0
    private weak var scrollView: NSScrollView?
    private var link: CADisplayLink?
    private var target = NSPoint.zero, place = NSPoint.zero, speed = CGVector.zero
    private var lastFrame = 0.0

    /// Moves what is under the pointer along one direction, if anything there scrolls that way.
    func move(_ view: NSView, by delta: NSPoint) {
        guard delta != .zero, let scroll = Self.scrollView(around: view, sideways: delta.x != 0) else { return }
        if scroll !== scrollView || link == nil { begin(scroll) }
        let isFlipped = scroll.documentView?.isFlipped ?? true
        target = clamped(NSPoint(x: target.x - delta.x, y: target.y + (isFlipped ? -delta.y : delta.y)), in: scroll)
    }

    /// Fingers have come down on the trackpad, which catches a page that is still moving.
    func stop() {
        link?.invalidate()
        (link, scrollView, speed) = (nil, nil, .zero)
    }

    private func begin(_ scroll: NSScrollView) {
        stop()
        scrollView = scroll
        place = scroll.contentView.bounds.origin
        target = place
        lastFrame = 0
        scroll.flashScrollers()
        let link = scroll.displayLink(target: self, selector: #selector(tick))
        let fastest = Float(scroll.window?.screen?.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, fastest), maximum: fastest, preferred: fastest)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scroll = scrollView else { return stop() }
        let time = lastFrame > 0 ? min(link.timestamp - lastFrame, 0.05) : link.duration
        lastFrame = link.timestamp
        // A page that measures itself as it goes can shift under us; go along with it.
        let actual = scroll.contentView.bounds.origin
        if abs(actual.x - place.x) + abs(actual.y - place.y) > 1 {
            target.x += actual.x - place.x
            target.y += actual.y - place.y
            place = actual
        }
        target = clamped(target, in: scroll)
        (place.x, speed.dx) = Self.ease(place.x, to: target.x, speed: speed.dx, over: time)
        (place.y, speed.dy) = Self.ease(place.y, to: target.y, speed: speed.dy, over: time)
        let hasArrived = abs(target.x - place.x) + abs(target.y - place.y) < 0.2 && abs(speed.dx) + abs(speed.dy) < 4
        if hasArrived { place = target }
        scroll.contentView.scroll(to: place)
        scroll.reflectScrolledClipView(scroll.contentView)
        place = scroll.contentView.bounds.origin
        if hasArrived { stop() }
    }

    /// One step of a spring that settles without bouncing.
    private static func ease(_ from: CGFloat, to target: CGFloat, speed: CGFloat, over time: CGFloat) -> (CGFloat, CGFloat) {
        let away = from - target, change = (speed + pull * away) * time, fade = exp(-pull * time)
        return (target + (away + change) * fade, (speed - pull * change) * fade)
    }

    private func clamped(_ point: NSPoint, in scroll: NSScrollView) -> NSPoint {
        scroll.contentView.constrainBoundsRect(NSRect(origin: point, size: scroll.contentView.bounds.size)).origin
    }

    private static func scrollView(around view: NSView, sideways: Bool) -> NSScrollView? {
        var next: NSView? = view
        while let view = next {
            if let scroll = view as? NSScrollView, let page = scroll.documentView {
                var room = scroll.contentView.bounds.size
                room.width -= scroll.contentInsets.left + scroll.contentInsets.right   // a toolbar covers part of it
                room.height -= scroll.contentInsets.top + scroll.contentInsets.bottom
                if sideways ? page.frame.width > room.width + 1 : page.frame.height > room.height + 1 { return scroll }
            }
            next = view.superview
        }
        return nil
    }
}
