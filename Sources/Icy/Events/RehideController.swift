//
//  RehideController.swift
//  Icy
//

import AppKit
import IcyCore

/// Hides sections again after they were shown (RH-01 to RH-04).
@MainActor
final class RehideController {
    unowned let app: AppModel
    private var timer: Timer?
    private var mouseMonitor: EventMonitor?
    private var observers = [NSObjectProtocol]()
    private var isActive = false

    init(app: AppModel) {
        self.app = app
    }

    private var settings: GeneralSettings { app.settings.general }

    func sectionsDidShow() {
        stop()
        guard settings.autoRehide else { return }
        isActive = true
        let center = NSWorkspace.shared.notificationCenter

        // Every strategy hides on a space change: the items would be
        // shown on a space the user just left.
        observers.append(center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.rehideStrategy != .timed else { return }
                self.app.menuBar.hideAll()
            }
        })

        switch settings.rehideStrategy {
        case .smart:
            // Clicks are checked by the input monitor; see `handleClick`.
            break
        case .timed:
            startTimedChecks()
        case .focusedApp:
            observers.append(center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let isIcy = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
                MainActor.assumeIsolated {
                    guard let self, !isIcy else { return }
                    self.app.menuBar.hideAll()
                }
            })
        }
    }

    func sectionsDidHide() {
        stop()
    }

    private func stop() {
        isActive = false
        timer?.invalidate()
        timer = nil
        mouseMonitor?.stop()
        mouseMonitor = nil
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: Timed (RH-03)

    private func startTimedChecks() {
        let monitor = EventMonitor(mask: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.updateTimedCheck()
        }
        monitor.start()
        mouseMonitor = monitor
        updateTimedCheck()
    }

    private func updateTimedCheck() {
        let insideMenuBar = app.input.isPointerInMenuBar() || app.iceBar.containsPointer(padding: 15)
        if insideMenuBar {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: settings.rehideInterval, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.timer = nil
                    if self.app.input.isPointerInMenuBar() || self.app.iceBar.containsPointer(padding: 15) {
                        return
                    }
                    self.app.menuBar.hideAll()
                }
            }
        }
    }

    // MARK: Smart (RH-02)

    /// Called by the input monitor for every mouse-down while active.
    func handleClick(windowNumber: Int, location: CGPoint) {
        guard isActive, settings.autoRehide, settings.rehideStrategy == .smart, app.menuBar.hasShownSection else {
            return
        }
        // Clicks on the Icy icon, inside the Ice Bar, or in the menu bar
        // never rehide.
        if let iconWindow = app.menuBar.icon.window, iconWindow.windowNumber == windowNumber { return }
        if app.iceBar.windowNumber == windowNumber || app.iceBar.containsPointer(padding: 0) { return }
        if app.input.isPointerInMenuBar() { return }
        if app.search.isVisible { return }

        let space = WindowServer.shared.activeSpace()
        Task {
            // Let the clicked window come forward first.
            try? await Task.sleep(for: .milliseconds(250))
            if WindowServer.shared.activeSpace() != space {
                self.app.menuBar.hideAll()
                return
            }
            // Only rehide when the click landed on a real window of a
            // regular app (or the Dock), not on the desktop or a menu.
            guard let point = Mouse.locationCG else { return }
            let window = WindowInfo.onScreenWindows()
                .filter { $0.layer < Int(CGWindowLevelForKey(.cursorWindow)) }
                .first { $0.bounds.contains(point) && !($0.title ?? "").isEmpty }
            guard let owner = window?.owningApplication else { return }
            if owner.bundleIdentifier != "com.apple.dock" {
                guard owner.isActive, owner.activationPolicy == .regular else { return }
            }
            self.app.menuBar.hideAll()
        }
    }
}
