//
//  InputMonitor.swift
//  Icy
//

import AppKit
import IcyCore

/// Watches the mouse for the menu bar show triggers and related features:
/// show on click, hover and scroll (MB-07 to MB-09), expanding every
/// section on Command-drag (MB-10), the secondary context menu (MB-12)
/// and smart rehide clicks (RH-02).
@MainActor
final class InputMonitor {
    unowned let app: AppModel
    private var mouseDownMonitor: EventMonitor?
    private var mouseUpMonitor: EventMonitor?
    private var dragMonitor: EventMonitor?
    private var scrollMonitor: EventMonitor?
    private var moveMonitor: EventMonitor?
    private var hoverTask: Task<Void, Never>?
    /// Nesting count for pauses during synthetic events.
    private var pauseCount = 0

    init(app: AppModel) {
        self.app = app
    }

    private var isPaused: Bool { pauseCount > 0 }

    func start() {
        mouseDownMonitor = EventMonitor(mask: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleMouseDown(event)
        }
        mouseUpMonitor = EventMonitor(mask: [.leftMouseUp]) { [weak self] _ in
            self?.handleMouseUp()
        }
        dragMonitor = EventMonitor(mask: [.leftMouseDragged]) { [weak self] event in
            self?.handleDrag(event)
        }
        scrollMonitor = EventMonitor(mask: [.scrollWheel]) { [weak self] event in
            self?.handleScroll(event)
        }
        moveMonitor = EventMonitor(mask: [.mouseMoved]) { [weak self] _ in
            self?.handleHover()
        }
        for monitor in [mouseDownMonitor, mouseUpMonitor, dragMonitor, scrollMonitor, moveMonitor] {
            monitor?.start()
        }
    }

    func pause() { pauseCount += 1 }
    func resume() { pauseCount = max(0, pauseCount - 1) }

    // MARK: Geometry

    /// The screen whose menu bar the pointer would interact with.
    private var screen: NSScreen? {
        if WindowServer.shared.isActiveSpaceFullScreen() || app.systemMenuBar.isMenuBarHiddenBySystem {
            return NSScreen.screenWithMouse
        }
        return NSScreen.activeMenuBarScreen
    }

    /// Whether the pointer is inside the menu bar (and the menu bar is on
    /// screen at all).
    func isPointerInMenuBar() -> Bool {
        guard let screen else { return false }
        // When the menu bar slides away, the dividers move above the
        // screen; use the hidden divider as the signal.
        if let frame = app.menuBar.hiddenDivider.frame, frame.minY >= screen.frame.maxY {
            return false
        }
        let point = Mouse.locationAppKit
        return screen.menuBarFrame.contains(point) || (point.y >= screen.frame.maxY - 1 && screen.frame.minX...screen.frame.maxX ~= point.x)
    }

    private func isPointerInApplicationMenus() -> Bool {
        guard let screen, var frame = AX.applicationMenuFrame(), let point = Mouse.locationCG else { return false }
        // Extend to the screen's left edge to cover the Apple menu gap.
        let screenMinX = CGDisplayBounds(screen.displayID).minX
        frame.size.width += frame.minX - screenMinX
        frame.origin.x = screenMinX
        return frame.contains(point)
    }

    private func isPointerOnItem() -> Bool {
        guard let point = Mouse.locationCG else { return false }
        return WindowServer.shared.statusItemWindowIDs(onScreenOnly: true, activeSpaceOnly: true).contains { id in
            guard let bounds = WindowServer.shared.bounds(of: id) else { return false }
            // Collapsed dividers span the screen; they don't count.
            return bounds.width < ControlItem.collapsedLength / 2 && bounds.contains(point)
        }
    }

    private func isPointerInNotch() -> Bool {
        guard let screen, var notch = screen.notchFrame else { return false }
        notch.size.height += 1
        return notch.contains(Mouse.locationAppKit)
    }

    /// An empty area: in the menu bar, but not on app menus, an item or
    /// the notch.
    func isPointerInEmptyMenuBarSpace() -> Bool {
        isPointerInMenuBar() && !isPointerInApplicationMenus() && !isPointerOnItem() && !isPointerInNotch()
    }

    // MARK: Handlers

    private func handleMouseDown(_ event: NSEvent) {
        guard !isPaused else { return }
        let settings = app.settings
        switch event.type {
        case .leftMouseDown:
            app.rehide.handleClick(windowNumber: event.windowNumber, location: Mouse.locationAppKit)
            guard isPointerInEmptyMenuBarSpace() else { return }
            let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .control {
                showSecondaryMenuIfEnabled()
                return
            }
            // A click in empty space turns hover off until the next hide.
            if settings.general.showOnHover {
                app.menuBar.showOnHoverAllowed = false
            }
            guard settings.general.showOnClick else { return }
            if flags == .option, app.menuBar.isEnabled(.alwaysHidden) {
                app.menuBar.toggle(.alwaysHidden, trigger: .emptyAreaClick)
            } else {
                app.menuBar.toggle(.hidden, trigger: .emptyAreaClick)
            }
        case .rightMouseDown:
            guard isPointerInEmptyMenuBarSpace() else { return }
            showSecondaryMenuIfEnabled()
        default:
            break
        }
    }

    private func showSecondaryMenuIfEnabled() {
        guard app.settings.advanced.enableSecondaryContextMenu else { return }
        let point = Mouse.locationAppKit
        Task {
            // Without the delay the menu closes on the same click.
            try? await Task.sleep(for: .milliseconds(100))
            app.menuBar.showSecondaryContextMenu(at: point)
        }
    }

    private func handleDrag(_ event: NSEvent) {
        guard !isPaused, !app.menuBar.isUserDragging else { return }
        guard event.modifierFlags.contains(.command), isPointerInMenuBar() else { return }
        app.menuBar.isUserDragging = true
    }

    private func handleMouseUp() {
        guard app.menuBar.isUserDragging else { return }
        app.menuBar.isUserDragging = false
        // The user may have rearranged items; record the new layout.
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            await app.items.refresh()
            app.layoutKeeper.userRearranged()
        }
    }

    private func handleScroll(_ event: NSEvent) {
        guard !isPaused, app.settings.general.showOnScroll, isPointerInMenuBar() else { return }
        let delta = (event.scrollingDeltaX + event.scrollingDeltaY) / 2
        if delta > 5 {
            app.menuBar.show(.hidden, trigger: .scroll)
        } else if delta < -5 {
            app.menuBar.hide(.hidden)
        }
    }

    private func handleHover() {
        guard !isPaused, app.settings.general.showOnHover, app.menuBar.showOnHoverAllowed else { return }
        let delay = app.settings.advanced.showOnHoverDelay
        let isShown = app.menuBar.isShown(.hidden)

        hoverTask?.cancel()
        if !isShown {
            guard isPointerInEmptyMenuBarSpace() else { return }
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, isPointerInEmptyMenuBarSpace() else { return }
                app.menuBar.show(.hidden, trigger: .hover)
            }
        } else {
            guard !isPointerInMenuBar(), !app.iceBar.containsPointer(padding: 15) else { return }
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, !isPointerInMenuBar(), !app.iceBar.containsPointer(padding: 15) else { return }
                app.menuBar.hide(.hidden)
            }
        }
    }
}
