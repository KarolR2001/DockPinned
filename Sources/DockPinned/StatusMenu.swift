import AppKit
import DockCore

/// The menu bar item. The menu is built only when it is opened.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private unowned let keeper: DockKeeper

    init(keeper: DockKeeper) {
        self.keeper = keeper
        super.init()
        let image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "DockPinned")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "DockPinned"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        keeper.refresh()
        menu.removeAllItems()
        label(menu, keeper.statusText)
        menu.addItem(.separator())

        if !keeper.isTrusted {
            add(menu, text("Open Accessibility Settings…"), #selector(openAccessibility))
        } else if keeper.displays.count > 1 {
            label(menu, text("Keep the Dock on:"))
            for display in keeper.displays {
                let entry = add(menu, display.name, #selector(choose(_:)))
                entry.representedObject = display.key
                entry.state = display.key == keeper.chosen ? .on : .off
                entry.indentationLevel = 1
            }
            menu.addItem(.separator())
            add(menu, text("Move Now"), #selector(moveNow)).isEnabled = keeper.canMoveNow
            add(menu, keeper.paused ? text("Resume") : text("Pause"), #selector(togglePause))
        }

        menu.addItem(.separator())
        add(menu, text("Launch at Login"), #selector(toggleLogin)).state = Supervision.isEnabled ? .on : .off
        add(menu, text("Quit DockPinned"), #selector(quit))
    }

    private func label(_ menu: NSMenu, _ title: String) {
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.isEnabled = false
        menu.addItem(entry)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        log.notice("Chosen in the menu: \(sender.title, privacy: .public)")
        keeper.choose(key)
    }
    @objc private func moveNow() { keeper.moveNow() }
    @objc private func togglePause() {
        keeper.paused.toggle()
        log.notice("\(self.keeper.paused ? "Paused" : "Resumed", privacy: .public)")
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleLogin() {
        func report(_ error: Error) {
            let alert = NSAlert()
            alert.messageText = text("Could not change Launch at Login")
            alert.informativeText = error.localizedDescription
            alert.runInFront()
        }
        log.notice("Launch at login: turning \(Supervision.isEnabled ? "off" : "on", privacy: .public)")
        if Supervision.isEnabled { return Supervision.disable(onError: report) }
        do { try Supervision.enable() } catch { report(error) }
    }
}

/// Asks once where to keep the Dock for a set of displays seen for the first time.
enum NewSetupQuestion {
    enum Answer { case display(String), notNow, dismissed }

    static func ask(displays: [Display], suggested: String?) -> Answer {
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        // Added through the menu: addItem(withTitle:) would drop a display with a repeated name.
        for display in displays { popup.menu?.addItem(NSMenuItem(title: display.name, action: nil, keyEquivalent: "")) }
        popup.selectItem(at: displays.firstIndex { $0.key == suggested } ?? 0)

        let alert = NSAlert()
        alert.messageText = text("Which display should keep the Dock?")
        alert.informativeText = text("This is a new set of displays. Your choice will be remembered, and you can change it in the menu.")
        alert.accessoryView = popup
        alert.addButton(withTitle: text("Remember"))
        alert.addButton(withTitle: text("Not Now"))
        switch alert.runInFront() {
        case .alertFirstButtonReturn: return .display(displays[popup.indexOfSelectedItem].key)
        case .alertSecondButtonReturn: return .notNow
        default: return .dismissed
        }
    }
}

private extension NSAlert {
    /// Shows the alert, then hands focus back to the app the user was in. If this app stayed
    /// active, macOS would send its menu bar icon every mouse movement and keep waking it up.
    @discardableResult
    func runInFront() -> NSApplication.ModalResponse {
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate()
        defer {
            if let previous, previous != .current {
                NSApp.yieldActivation(to: previous)
                previous.activate(from: .current)
            }
            NSApp.deactivate()
        }
        return runModal()
    }
}
