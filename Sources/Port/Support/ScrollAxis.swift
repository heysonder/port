import AppKit

/// Keeps a trackpad swipe going the way it is meant. AppKit gives a whole swipe to whatever its first pixels point
/// at, and fingers rarely start straight: a swipe down a page that began slightly sideways moved nothing at all.
/// This sends on one direction at a time, and when the fingers turn out to be going the other way, ends that
/// scroll and begins a new one.
@MainActor
final class ScrollAxis {
    private enum Axis { case vertical, horizontal }
    static let shared = ScrollAxis()
    private var monitor: Any?
    private var axis: Axis?
    private var isSwiping = false
    /// How far the fingers have gone lately, each way. Older movement counts for less and less.
    private var x = 0.0, y = 0.0

    static func start() {
        guard shared.monitor == nil else { return }
        shared.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // AppKit calls this on the main thread and the event never leaves it.
            nonisolated(unsafe) let event = event
            let taken = MainActor.assumeIsolated {
                guard let window = event.window else { return false }
                ScrollPace.shared.scrolled(in: window)
                return shared.handle(event, at: event.locationInWindow, in: window)
            }
            return taken ? nil : event
        }
    }

    /// Returns false for an event that should go its usual way.
    func handle(_ event: NSEvent, at point: NSPoint, in window: NSWindow) -> Bool {
        // A mouse wheel has no beginning or end, and is left alone.
        guard event.hasPreciseScrollingDeltas, !(event.phase.isEmpty && event.momentumPhase.isEmpty),
              let content = window.contentView, let frame = content.superview else { return false }
        let view = frame.hitTest(frame.convert(point, from: nil)) ?? content
        // A web page scrolls itself and takes no notice of an event made here, so its swipes go their usual way.
        if sequence(first: view, next: \.superview).contains(where: { $0.className.contains("WKWebView") }) { return false }
        if event.phase.contains(.mayBegin) || event.phase.contains(.began) { ScrollGlide.shared.stop() }
        // While gliding, the page never hears of a swipe at all. One that heard only the start of it would wait for the
        // rest, and stay wherever it had been pulled to.
        let isKept = ScrollGlide.isOn
        if event.phase.contains(.began) { (axis, isSwiping, x, y) = (nil, true, 0, 0) }
        guard isSwiping else {   // coasting after the fingers have left
            guard let axis else { return isKept }
            send(event, axis, to: view)
            return true
        }
        x = x * 0.8 + event.scrollingDeltaX
        y = y * 0.8 + event.scrollingDeltaY
        let isOver = event.phase.contains(.ended) || event.phase.contains(.cancelled)
        if isOver { isSwiping = false }
        guard let current = axis else {
            if isOver { return isKept }
            guard abs(x) + abs(y) >= 4 else { return true }   // too soon to tell
            let chosen: Axis = abs(x) > abs(y) * 1.5 ? .horizontal : .vertical   // pages are mostly read downwards
            axis = chosen
            send(event, chosen, phase: .began, to: view)
            return true
        }
        let (along, across) = current == .vertical ? (abs(y), abs(x)) : (abs(x), abs(y))
        if !isOver, across > 8, across > along * 2 {
            let other: Axis = current == .vertical ? .horizontal : .vertical
            axis = other
            send(event, current, phase: .ended, to: view)
            send(event, other, phase: .began, to: view)
        } else {
            send(event, current, to: view)
        }
        return true
    }

    /// Passes on only the part of the event along one direction, to what is under the pointer, as the window would.
    private func send(_ event: NSEvent, _ axis: Axis, phase: CGScrollPhase? = nil, to view: NSView) {
        if ScrollGlide.isOn {
            if phase == .ended { return }   // the same event goes on to begin the other direction
            let delta = axis == .vertical ? NSPoint(x: 0, y: event.scrollingDeltaY) : NSPoint(x: event.scrollingDeltaX, y: 0)
            ScrollGlide.shared.move(view, by: delta)
            return
        }
        guard let copy = event.cgEvent?.copy() else { return view.scrollWheel(with: event) }
        var cleared: [CGEventField] = axis == .vertical
            ? [.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2]
            : [.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1]
        if phase == .ended { cleared += [.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2] }
        for field in cleared { copy.setIntegerValueField(field, value: 0) }
        if let phase { copy.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        view.scrollWheel(with: NSEvent(cgEvent: copy) ?? event)
    }
}
