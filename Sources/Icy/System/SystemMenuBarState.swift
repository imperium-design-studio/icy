//
//  SystemMenuBarState.swift
//  Icy
//

import AppKit
import IcyCore
import Observation

/// macOS's own menu bar settings that affect Icy (MB-21, AP-11).
@MainActor
@Observable
final class SystemMenuBarState {
    /// Whether macOS hides the menu bar on the desktop (auto-hide).
    private(set) var isAutoHideEnabled = false
    /// Whether the menu bar is hidden right now by the system.
    private(set) var isMenuBarHiddenBySystem = false

    @ObservationIgnored private var observers = [NSObjectProtocol]()
    @ObservationIgnored private var timer: Timer?

    func start() {
        refresh()
        let distributed = DistributedNotificationCenter.default()
        for name in ["AppleInterfaceMenuBarHidingChangedNotification", "AppleInterfaceThemeChangedNotification"] {
            observers.append(distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        // The hiding setting has no reliable notification on every
        // release; a slow poll covers it.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 2
    }

    func refresh() {
        let global = UserDefaults(suiteName: UserDefaults.globalDomain)
        let autoHide = global?.bool(forKey: "_HIHideMenuBar") ?? false
        let options = NSApp.currentSystemPresentationOptions
        let hidden = autoHide || options.contains(.hideMenuBar) || options.contains(.autoHideMenuBar)
        if autoHide != isAutoHideEnabled { isAutoHideEnabled = autoHide }
        if hidden != isMenuBarHiddenBySystem { isMenuBarHiddenBySystem = hidden }
    }

    /// Opens the Menu Bar pane of System Settings, where the user can turn
    /// off auto-hide or allow an app's item back into the menu bar.
    func openMenuBarSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.MenuBar-Settings.extension",
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension",
        ]
        for string in candidates {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Saved items whose app is running but whose item isn't in the menu
    /// bar. The most likely cause is that the app was turned off in
    /// System Settings > Menu Bar > Allow in the Menu Bar.
    func possiblyDisallowedItems(saved: SavedLayout, present: Set<ItemTag>) -> [ItemTag] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return SectionName.allCases
            .flatMap { saved[$0] }
            .filter { !present.contains($0) && running.contains($0.namespace) && !$0.isEphemeral }
    }
}
