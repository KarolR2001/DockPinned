import Foundation
import os

/// Bundle identifier; also names the settings, the log and the launchd job.
let appID = "io.github.karolr2001.DockPinned"

/// Written only on rare events (displays, sleep, menu, moves), never while the mouse moves.
/// Read it with: /usr/bin/log show --last 1h --predicate 'subsystem == "io.github.karolr2001.DockPinned"'
let log = Logger(subsystem: appID, category: "app")

/// Interface text in the system language. The key is the English text, so a missing translation
/// falls back to English. Translations live in Resources/<language>.lproj/Localizable.strings.
func text(_ english: String) -> String {
    NSLocalizedString(english, comment: "")
}
