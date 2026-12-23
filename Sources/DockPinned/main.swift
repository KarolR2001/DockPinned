import AppKit
import DockCore

/// Decides when to guard, when to move the Dock and when to ask. Driven only by system
/// notifications and one-shot timers; nothing polls.
final class DockKeeper {
    private(set) var displays: [Display] = []
    private(set) var chosen: String?
    var paused = false { didSet { restart() } }

    private let edgeGuard = EdgeGuard()
    private let store = UserDefaults.standard
    private let choicesKey = "displayChoices"
    private var pending: Timer?
    private var moving = false
    private var asking = false
    private var postponedSetup: String?
    private var failures = 0
    private var interruptions = 0
    private var wasTrusted: Bool?
    private var shouldReport = false

    private static let settleDelay: TimeInterval = 3
    private static let newSetupDelay: TimeInterval = 5 // docking stations bring displays up one by one
    private static let requiredIdle: TimeInterval = 1
    private static let maxFailures = 3
    private static let maxInterruptions = 10

    // MARK: State shown in the menu

    var isTrusted: Bool { AXIsProcessTrusted() }
    private var setup: String { configurationKey(displays) }
    private var choices: [String: String] { store.dictionary(forKey: choicesKey) as? [String: String] ?? [:] }

    private var dockDisplay: Display? {
        guard let bounds = DockMover.dockBounds() else { return nil }
        return displays.first { $0.bounds == bounds }
    }

    private var dockIsAtBottom: Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        let side = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String
        return side == nil || side == "bottom"
    }

    /// Without separate Spaces the Dock never leaves the main display, so there is nothing to do.
    private var canWork: Bool { !paused && isTrusted && dockIsAtBottom && NSScreen.screensHaveSeparateSpaces }

    private var edgeOfChosen: CGPoint? {
        displays.first { $0.key == chosen }.flatMap { summonPoint(for: $0, among: displays) }
    }

    var canMoveNow: Bool {
        canWork && !moving && edgeOfChosen != nil && dockDisplay?.key != chosen
    }

    var statusText: String {
        if !isTrusted { return text("Needs Accessibility permission") }
        if displays.count < 2 { return text("One display, nothing to guard") }
        if paused { return text("Paused") }
        if !NSScreen.screensHaveSeparateSpaces { return text("Not needed: displays share one Space") }
        if !dockIsAtBottom { return text("Inactive: the Dock is on the side") }
        guard chosen != nil else { return text("Choose a display for this setup") }
        if !edgeGuard.isActive && !guardedZones(displays: displays, chosen: chosen).isEmpty { return text("Could not start guarding") }
        if dockDisplay?.key == chosen { return text("The Dock is in place") }
        if edgeOfChosen == nil { return text("macOS cannot show the Dock on this display") }
        return failures >= Self.maxFailures ? text("Could not move the Dock") : text("The Dock will return when the mouse rests")
    }

    // MARK: Triggers

    func start() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.screensChanged() }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didWakeNotification) {
            log.notice("Woke up")
            $0.restart()
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.restart() }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.restart() }
        let system = DistributedNotificationCenter.default()
        observe(system, Notification.Name("com.apple.screenIsUnlocked")) {
            log.notice("Screen unlocked")
            $0.restart()
        }
        // Sent when the Accessibility list changes; the new state is readable a moment later.
        observe(system, Notification.Name("com.apple.accessibility.api")) { keeper in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { keeper.restart() }
        }
        restart()
        logDisplays()
    }

    private func logDisplays() {
        let names = displays.map(\.name).joined(separator: ", ")
        let home = displays.first { $0.key == chosen }?.name ?? "not chosen yet"
        log.notice("Displays: \(names, privacy: .public). Dock belongs on: \(home, privacy: .public)")
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (DockKeeper) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { action(self) }
        }
    }

    /// macOS sends this both when displays change and when the Dock moves between them.
    private func screensChanged() {
        let before = (setup, displays)
        reloadDisplays()
        if before.0 != setup {
            postponedSetup = nil
            if asking { NSApp.abortModal() }
        }
        if before.1 != displays {
            logDisplays()
            return restart()
        }
        guard !moving else { return }

        updateGuard()
        guard let chosen, !paused else { return }
        guard let dock = dockDisplay else { return restart(after: 1) } // the Dock is restarting
        guard dock.key != chosen else { return }
        if ProcessInfo.processInfo.systemUptime - edgeGuard.lastOptionPass < 3 {
            log.notice("Moved with Option to \(dock.name, privacy: .public), remembering")
            choose(dock.key)
        } else {
            log.notice("The Dock left for \(dock.name, privacy: .public), bringing it back")
            restart(after: 1)
        }
    }

    private func restart() {
        reloadDisplays()
        restart(after: chosen == nil ? Self.newSetupDelay : Self.settleDelay)
    }

    private func restart(after delay: TimeInterval) {
        shouldReport = true
        failures = 0
        interruptions = 0
        updateGuard()
        schedule(after: delay)
    }

    /// Brings the menu up to date; also catches a permission change that was not announced.
    func refresh() {
        reloadDisplays()
        let wasActive = edgeGuard.isActive
        updateGuard()
        if edgeGuard.isActive && !wasActive { schedule(after: Self.settleDelay) }
    }

    // MARK: Commands

    func choose(_ key: String) {
        var saved = choices
        saved[setup] = key
        store.set(saved, forKey: choicesKey)
        chosen = key
        restart(after: 0.3)
    }

    func moveNow() {
        failures = 0
        interruptions = 0
        // Late enough for the menu to close and the click to end.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.moveDock() }
    }

    // MARK: Work

    private func reloadDisplays() {
        displays = distinguished(NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
                  let key = CFUUIDCreateString(nil, uuid) as String? else { return nil }
            return Display(key: key, name: screen.localizedName, bounds: CGDisplayBounds(number.uint32Value))
        })
        chosen = choices[setup]
    }

    private func updateGuard() {
        if isTrusted != wasTrusted {
            wasTrusted = isTrusted
            log.notice("Accessibility permission: \(self.isTrusted ? "granted" : "missing", privacy: .public)")
        }
        if !edgeGuard.protect(canWork ? guardedZones(displays: displays, chosen: chosen) : []) {
            log.error("macOS refused the event taps")
        }
    }

    private func schedule(after delay: TimeInterval) {
        pending?.invalidate()
        pending = nil
        guard !paused, displays.count > 1 else { return }
        // Default run loop mode on purpose: never fires while a menu is open.
        pending = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.settle() }
        pending?.tolerance = delay * 0.1
    }

    private func settle() {
        guard canWork, !moving, !asking, displays.count > 1 else { return }
        guard !screenIsLocked else { return report("Screen locked, waiting for it to be unlocked") }
        guard chosen != nil else { return askAboutNewSetup() }
        guard edgeOfChosen != nil else { return report("The chosen display's bottom edge is covered by another display") }
        guard let dock = dockDisplay else {
            report("The Dock was not found")
            failures += 1
            if failures < Self.maxFailures { schedule(after: Self.settleDelay) }
            return
        }
        guard dock.key != chosen else { return report("The Dock is in place on \(dock.name)") }
        report("The Dock is on \(dock.name), moving it once the mouse rests")

        let idle = [CGEventType.mouseMoved, .leftMouseDragged, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
        if idle < Self.requiredIdle || NSEvent.pressedMouseButtons != 0 {
            return schedule(after: max(Self.requiredIdle - idle, 0.2))
        }
        moveDock()
    }

    private func moveDock() {
        guard canMoveNow, let edge = edgeOfChosen, let target = displays.first(where: { $0.key == chosen }) else { return }
        moving = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DockMover.summon(to: target.bounds, edge: edge)
            DispatchQueue.main.async { self.finished(result, target) }
        }
    }

    private func finished(_ result: MoveResult, _ target: Display) {
        moving = false
        log.notice("Move to \(target.name, privacy: .public): \(String(describing: result), privacy: .public)")
        switch result {
        case .moved:
            // Displays or the choice may have changed while the pointer was busy.
            if target.key != chosen { schedule(after: Self.settleDelay) }
        case .failed:
            failures += 1
            if failures < Self.maxFailures { schedule(after: Self.settleDelay) }
        case .interrupted:
            interruptions += 1
            if interruptions < Self.maxInterruptions { schedule(after: Self.requiredIdle) }
        }
    }

    private func askAboutNewSetup() {
        guard postponedSetup != setup else { return }
        asking = true
        log.notice("New set of displays, asking where to keep the Dock")
        let answer = NewSetupQuestion.ask(displays: displays, suggested: dockDisplay?.key)
        asking = false
        switch answer {
        case .display(let key):
            log.notice("Answer: \(self.displays.first { $0.key == key }?.name ?? "", privacy: .public)")
            choose(key)
        case .notNow:
            log.notice("Answer: not now")
            postponedSetup = setup
        case .dismissed:
            log.notice("Question withdrawn, the displays changed")
            restart()
        }
    }

    /// Logs the outcome once per event, not on every retry.
    private func report(_ outcome: String) {
        guard shouldReport else { return }
        shouldReport = false
        log.notice("\(outcome, privacy: .public)")
    }

    private var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let keeper = DockKeeper()
    private var menu: StatusMenu?
    private var watchdog: Watchdog?
    private var termination: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Being asked to stop is not a crash: exit cleanly, so that launchd does not restart the app.
        signal(SIGTERM, SIG_IGN)
        termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termination?.setEventHandler { NSApp.terminate(nil) }
        termination?.activate()
        if Supervision.isSupervised { watchdog = Watchdog() }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        log.notice("Started \(version, privacy: .public) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString, privacy: .public), \(Supervision.isSupervised ? "supervised by launchd" : "standalone", privacy: .public)")
        menu = StatusMenu(keeper: keeper)
        keeper.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        log.notice("Quitting")
    }
}

if Supervision.handOver() { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
