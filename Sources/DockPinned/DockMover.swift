import AppKit
import DockCore

enum MoveResult { case moved, failed, interrupted }

/// Finds the Dock and moves it. macOS has no API for moving it, so the pointer briefly
/// pushes against the bottom edge of the target display, as a person would.
enum DockMover {
    /// The Dock's window covers exactly the display the Dock is on.
    static func dockBounds() -> CGRect? {
        // A Dock that is hidden automatically is found only among the off-screen windows.
        dockBounds(in: .optionOnScreenOnly) ?? dockBounds(in: .optionAll)
    }

    private static func dockBounds(in list: CGWindowListOption) -> CGRect? {
        guard let windows = CGWindowListCopyWindowInfo(list, kCGNullWindowID) as? [[String: Any]],
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        else { return nil }
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        let window = windows.first {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == dockLevel
        }
        guard let bounds = window?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    /// Pushes at `edge` until the Dock shows up on `target`. Blocks for up to ~1.2 s; call off the main thread.
    static func summon(to target: CGRect, edge: CGPoint) -> MoveResult {
        guard let home = CGEvent(source: nil)?.location else { return .failed }
        let source = CGEventSource(stateID: .hidSystemState)
        func move(to point: CGPoint, deltaY: Int64) {
            let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []
            event?.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
            event?.post(tap: .cghidEventTap)
        }
        defer {
            CGWarpMouseCursorPosition(home)
            CGAssociateMouseAndMouseCursorPosition(1)
            // A plain warp sends no event and would leave Dock icons magnified.
            move(to: home, deltaY: 0)
        }

        CGWarpMouseCursorPosition(CGPoint(x: edge.x, y: edge.y - 40))
        CGAssociateMouseAndMouseCursorPosition(1)
        usleep(20_000)
        for step in 1...5 {
            move(to: CGPoint(x: edge.x, y: edge.y - 40 + CGFloat(step) * 8), deltaY: 8)
            usleep(8_000)
        }
        for push in 1...120 {
            if let now = CGEvent(source: nil)?.location, abs(now.x - edge.x) > 4 || abs(now.y - edge.y) > 4 {
                return .interrupted // the user took the mouse
            }
            move(to: edge, deltaY: 12)
            usleep(8_000)
            // Asking for the window list on every push would be wasteful.
            if push % 4 == 0, dockBounds() == target { return .moved }
        }
        return .failed
    }
}
