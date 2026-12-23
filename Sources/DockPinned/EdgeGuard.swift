import AppKit
import DockCore

/// Keeps the pointer off the protected edges.
///
/// Invisible strips on those edges wake the app only when the pointer reaches one. Until then the
/// mouseMoved tap is disabled, so ordinary mouse movement costs nothing.
final class EdgeGuard {
    /// When the pointer last crossed a protected edge with Option held (system uptime).
    private(set) var lastOptionPass: TimeInterval = -.infinity

    private var zones: [EdgeZone] = []
    private var strips: [NSPanel] = []
    private var moveTap: CFMachPort?
    private var dragTap: CFMachPort?
    private var awake = false
    private var reentries = 0
    private var hiddenStrip: NSPanel?

    private static let reentriesBeforeHiding = 40 // about a third of a second

    var isActive: Bool { moveTap != nil }

    /// Replaces the protected edges. Returns false if macOS refused the event taps.
    @discardableResult
    func protect(_ newZones: [EdgeZone]) -> Bool {
        if newZones == zones, newZones.isEmpty || isActive { return true }
        stop()
        guard !newZones.isEmpty else { return true }
        guard let move = makeTap(.mouseMoved), let drag = makeTap(.leftMouseDragged) else {
            stop()
            return false
        }
        zones = newZones
        moveTap = move
        dragTap = drag
        CGEvent.tapEnable(tap: move, enable: false)
        strips = newZones.map(makeStrip)
        // The pointer may already be resting on an edge, in which case nothing "enters" the strip.
        if let point = CGEvent(source: nil)?.location, judge(point, zones: zones) != .away { wake() }
        return true
    }

    private func stop() {
        strips.forEach { $0.close() }
        strips = []
        zones = []
        awake = false
        reentries = 0
        hiddenStrip = nil
        for tap in [moveTap, dragTap].compactMap({ $0 }) { CFMachPortInvalidate(tap) }
        moveTap = nil
        dragTap = nil
    }

    private func wake() {
        guard !awake, let moveTap else { return }
        awake = true
        CGEvent.tapEnable(tap: moveTap, enable: true)
    }

    private func sleep() {
        guard awake, let moveTap else { return }
        awake = false
        CGEvent.tapEnable(tap: moveTap, enable: false)
        reentries = 0
        hiddenStrip?.orderFrontRegardless()
        hiddenStrip = nil
    }

    /// While the pointer is held at an edge, every push enters the strip again. Hiding the strip
    /// stops that, but showing and hiding a window is costly too, so only do it for a long push.
    private func entered(_ strip: NSPanel) {
        guard awake else { return wake() }
        reentries += 1
        guard reentries >= Self.reentriesBeforeHiding, hiddenStrip == nil else { return }
        hiddenStrip = strip
        strip.orderOut(nil)
    }

    // MARK: Event taps

    private func makeTap(_ type: CGEventType) -> CFMachPort? {
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << type.rawValue,
            callback: { _, type, event, context in
                Unmanaged<EdgeGuard>.fromOpaque(context!).takeUnretainedValue().handle(type, event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
        return tap
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        guard type == .mouseMoved || type == .leftMouseDragged else {
            // Sent when macOS disables a tap, but also after we put one to sleep ourselves:
            // revive only what is meant to be running.
            if let dragTap { CGEvent.tapEnable(tap: dragTap, enable: true) }
            if awake, let moveTap { CGEvent.tapEnable(tap: moveTap, enable: true) }
            return
        }
        let point = event.location
        switch judge(point, zones: zones) {
        case .away:
            sleep()
        case .near:
            break
        case .hold(let y):
            if event.flags.contains(.maskAlternate) {
                lastOptionPass = ProcessInfo.processInfo.systemUptime
            } else {
                event.location = CGPoint(x: point.x, y: y)
            }
        }
    }

    // MARK: Strips

    private func makeStrip(_ zone: EdgeZone) -> NSPanel {
        // CG coordinates grow downwards from the main display's top, AppKit's upwards from its bottom.
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let frame = NSRect(x: zone.minX, y: mainHeight - zone.bottom, width: zone.maxX - zone.minX, height: EdgeZone.stripHeight)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none // otherwise macOS animates even this invisible window
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // Set explicitly: otherwise macOS lets events through fully transparent windows.
        panel.ignoresMouseEvents = false
        panel.contentView = StripView { [weak self, weak panel] in
            if let panel { self?.entered(panel) }
        }
        panel.orderFrontRegardless()
        return panel
    }
}

private final class StripView: NSView {
    private let onEnter: () -> Void

    init(onEnter: @escaping () -> Void) {
        self.onEnter = onEnter
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func isAccessibilityElement() -> Bool { false }
}
