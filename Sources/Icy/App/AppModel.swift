//
//  AppModel.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import os
import SwiftUI

/// The root of Icy's state. Owns every subsystem and wires them together.
@MainActor
@Observable
final class AppModel {
    let settings = SettingsStore()
    let permissions = PermissionsModel()
    let systemMenuBar = SystemMenuBarState()
    let items = MenuBarItemStore()
    let images = ItemImageCache()
    @ObservationIgnored let mover = MenuBarItemMover()

    // Subsystems that need a reference back to the model.
    @ObservationIgnored private(set) var menuBar: MenuBarController!
    @ObservationIgnored private(set) var input: InputMonitor!
    @ObservationIgnored private(set) var rehide: RehideController!
    @ObservationIgnored private(set) var temporaryShow: TemporaryShowController!
    @ObservationIgnored private(set) var layoutKeeper: LayoutKeeper!
    @ObservationIgnored private(set) var hotkeys: HotkeyCenter!
    private(set) var iceBar: IceBarController!
    private(set) var search: SearchController!
    private(set) var appearance: AppearanceController!
    private(set) var spacing: SpacingController!

    @ObservationIgnored private var settingsWindow: NSWindow?
    @ObservationIgnored private var onboardingWindow: NSWindow?
    @ObservationIgnored private var hasStartedItemManagement = false
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "App")

    init() {
        menuBar = MenuBarController(app: self)
        input = InputMonitor(app: self)
        rehide = RehideController(app: self)
        temporaryShow = TemporaryShowController(app: self)
        layoutKeeper = LayoutKeeper(app: self)
        hotkeys = HotkeyCenter(app: self)
        iceBar = IceBarController(app: self)
        search = SearchController(app: self)
        appearance = AppearanceController(app: self)
        spacing = SpacingController(app: self)
    }

    var isSettingsWindowVisible: Bool {
        settingsWindow?.isVisible == true
    }

    // MARK: Startup

    func start() {
        items.controlItemWindows = { [weak self] in self?.menuBar.controlItemWindows ?? [:] }
        items.controlItemFrames = { [weak self] in self?.menuBar.controlItemFrames ?? [:] }
        items.isPaused = { [weak self] in self?.mover.isBusy ?? false }
        items.onChange = { [weak self] newItems, isInitial in
            guard let self else { return }
            self.images.prune(keeping: Set(self.items.allItems.map(\.tag)))
            self.layoutKeeper.itemsChanged(newItems: newItems, isInitial: isInitial)
        }
        mover.onBusyChanged = { [weak self] busy in
            busy ? self?.input.pause() : self?.input.resume()
        }
        settings.onChange = { [weak self] old, new in
            self?.settingsChanged(from: old, to: new)
        }
        permissions.onChange = { [weak self] in
            self?.permissionsChanged()
        }

        // Section hiding only needs Icy's own status items, so it works
        // before any permission is granted.
        menuBar.applyState()
        systemMenuBar.start()
        hotkeys.start()
        appearance.start()
        input.start()

        if permissions.canRun && settings.document.hasCompletedOnboarding {
            permissions.startMonitoring(interval: 30)
            startItemManagement()
        } else {
            showOnboarding()
        }
    }

    /// Starts everything that needs Accessibility.
    private func startItemManagement() {
        guard !hasStartedItemManagement, permissions.canRun else { return }
        hasStartedItemManagement = true
        items.startPolling()
        Task { await items.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { _ in
            let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            Task { await ItemSourceResolver.shared.applicationsChanged(running: running) }
        }
    }

    private func stopItemManagement() {
        guard hasStartedItemManagement else { return }
        hasStartedItemManagement = false
        items.stopPolling()
    }

    /// PM-04: react to permissions granted or revoked while running.
    private func permissionsChanged() {
        if permissions.canRun {
            if settings.document.hasCompletedOnboarding || onboardingWindow == nil {
                startItemManagement()
            }
        } else {
            logger.warning("Accessibility access was revoked; item management paused")
            stopItemManagement()
            iceBar.close()
            search.close()
            if onboardingWindow == nil { showOnboarding() }
        }
        if !permissions.hasScreenRecording {
            // Surfaces that depend on images fall back to their
            // permission messages on next display.
            iceBar.close()
        }
    }

    private func settingsChanged(from old: SettingsDocument, to new: SettingsDocument) {
        if old.general != new.general || old.advanced != new.advanced {
            menuBar.applyState()
        }
        if old.general.useIceBar != new.general.useIceBar {
            menuBar.hideAll()
        }
        if old.advanced.enableAlwaysHiddenSection != new.advanced.enableAlwaysHiddenSection {
            if !new.advanced.enableAlwaysHiddenSection { menuBar.hide(.alwaysHidden) }
            hotkeys.reload()
            Task { await items.refresh() }
        }
        if old.hotkeys != new.hotkeys {
            hotkeys.reload()
        }
        if old.appearance != new.appearance {
            appearance.update()
        }
        if old.general.showIcyIcon != new.general.showIcyIcon {
            Task { await items.refresh() }
        }
    }

    // MARK: Windows

    func openSettings() {
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        menuBar.showApplicationMenus()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        Task { await items.refresh() }
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.title = "Icy Settings"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(app: self))
        window.setFrameAutosaveName("IcySettingsWindow")
        if !window.setFrameUsingName("IcySettingsWindow") {
            window.center()
        }
        return window
    }

    func showOnboarding() {
        permissions.startMonitoring(interval: 1)
        let window = onboardingWindow ?? {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 520, height: 480),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: true
            )
            window.title = "Welcome to Icy"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: OnboardingView(app: self) { [weak self] in
                self?.finishOnboarding()
            })
            window.center()
            return window
        }()
        onboardingWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func finishOnboarding() {
        guard permissions.canRun else { return }
        settings.document.hasCompletedOnboarding = true
        onboardingWindow?.close()
        onboardingWindow = nil
        permissions.startMonitoring(interval: 30)
        startItemManagement()
    }
}
