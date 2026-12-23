import AppKit

/// Starts the app at login and brings it back after a crash, by letting launchd run it.
/// Leaving through "Quit" exits with status 0, which launchd treats as intended.
///
/// Uses a plain file in ~/Library/LaunchAgents rather than SMAppService: without an Apple Team ID
/// the latter ties the job to one exact build, and launchd then refuses to start any rebuilt one.
enum Supervision {
    private static let label = "\(appID).agent"
    private static let marker = "DOCKPINNED_SUPERVISED"
    private static let standaloneFlag = "--standalone"
    private static let domain = "gui/\(getuid())"
    private static let file = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist")

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Whether launchd started this very process, and so will restart it.
    static let isSupervised = ProcessInfo.processInfo.environment[marker] == "1"

    /// When opened by hand although launchd should be running the app, passes the job to launchd.
    /// Returns true if this process is then no longer needed.
    static func handOver() -> Bool {
        guard !isSupervised, isEnabled, !CommandLine.arguments.contains(standaloneFlag) else { return false }
        return startSupervisedCopy()
    }

    static func enable() throws {
        let job: [String: Any] = [
            "Label": label,
            "ProgramArguments": [Bundle.main.executablePath ?? ""],
            "EnvironmentVariables": [marker: "1"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: file, options: .atomic)
        if !isSupervised, startSupervisedCopy() { NSApp.terminate(nil) }
    }

    static func disable(onError: @escaping (Error) -> Void) {
        func remove() {
            do { try FileManager.default.removeItem(at: file) } catch { return onError(error) }
            // Not waiting for it: this makes launchd stop this very process if it is supervised.
            launchctl("bootout", "\(domain)/\(label)")
        }
        guard isSupervised else { return remove() }
        // Leave an unsupervised copy behind, so that turning autostart off does not quit the app.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.arguments = [standaloneFlag]
        configuration.environment = [marker: "0"] // it would inherit "1" from this process
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error { onError(error) } else { remove() }
            }
        }
    }

    /// Never assumes launchd succeeded: stepping aside for a copy that is not there would leave
    /// the Dock unguarded.
    private static func startSupervisedCopy() -> Bool {
        launchctl("bootstrap", domain, file.path)?.waitUntilExit()    // fails if already loaded
        launchctl("kickstart", "\(domain)/\(label)")?.waitUntilExit() // does nothing if already running
        // launchd starts a job at most once per 10 s, so right after a restart this can take a while.
        for _ in 0..<120 {
            let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            if copies.contains(where: { $0 != .current && !$0.isTerminated }) { return true }
            usleep(100_000)
        }
        log.error("launchd did not start the app, staying unsupervised")
        return false
    }

    @discardableResult
    private static func launchctl(_ arguments: String...) -> Process? {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        return process
    }
}

/// launchd notices a crash but not a freeze. This checks now and then that the main thread still
/// answers, and if not, exits with an error so that launchd starts the app afresh.
final class Watchdog {
    private static let interval: TimeInterval = 30
    private static let allowedMisses = 2 // one can be a coincidence, e.g. right after waking up

    private let queue = DispatchQueue(label: "watchdog", qos: .utility)
    private let timer: DispatchSourceTimer
    private var unanswered = 0 // only touched on `queue`

    init() {
        timer = DispatchSource.makeTimerSource(queue: queue)
        // Uptime clock: does not run while the Mac sleeps.
        timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .seconds(10))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.activate()
    }

    private func check() {
        if unanswered >= Self.allowedMisses {
            log.error("Main thread is stuck, restarting")
            _exit(1)
        }
        unanswered += 1
        DispatchQueue.main.async { self.queue.async { self.unanswered = 0 } }
    }
}
