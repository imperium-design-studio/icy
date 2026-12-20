//
//  IceBarController.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import SwiftUI

/// The floating bar that shows hidden items below the menu bar instead
/// of expanding them in place (IB-01 to IB-06).
@MainActor
@Observable
final class IceBarController {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private var panel: IceBarPanel?
    @ObservationIgnored private var dismissMonitor: EventMonitor?
    @ObservationIgnored private var keyMonitor: EventMonitor?

    /// The section shown, while the bar is open.
    private(set) var section: SectionName?
    private(set) var colorSample: MenuBarColorSampler.Sample?

    init(app: AppModel) {
        self.app = app
    }

    var isVisible: Bool { panel?.isVisible == true }

    var windowNumber: Int? { panel?.windowNumber }

    func containsPointer(padding: CGFloat) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.frame.insetBy(dx: -padding, dy: -padding).contains(Mouse.locationAppKit)
    }

    func toggle(section: SectionName, trigger: ShowTrigger) {
        if isVisible, self.section == section {
            close()
        } else {
            show(section: section, trigger: trigger)
        }
    }

    func show(section: SectionName, trigger: ShowTrigger) {
        guard let screen = targetScreen(for: trigger) else { return }
        self.section = section
        colorSample = MenuBarColorSampler.sample(for: screen)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        Task {
            await app.items.refresh()
            await app.images.update(items: app.items[section])
            position(panel, on: screen, trigger: trigger)
        }
        position(panel, on: screen, trigger: trigger)
        panel.orderFrontRegardless()
        startDismissMonitors()
        app.menuBar.applyState()
    }

    func close() {
        guard let panel, panel.isVisible else {
            section = nil
            return
        }
        panel.orderOut(nil)
        section = nil
        dismissMonitor?.stop()
        keyMonitor?.stop()
        app.menuBar.applyState()
        if !app.menuBar.hasShownSection {
            app.rehide.sectionsDidHide()
            app.menuBar.showOnHoverAllowed = true
        }
    }

    // MARK: Layout

    private func targetScreen(for trigger: ShowTrigger) -> NSScreen? {
        if trigger.isPointerTriggered { return NSScreen.screenWithMouse ?? NSScreen.activeMenuBarScreen }
        return app.menuBar.icon.screen ?? NSScreen.activeMenuBarScreen
    }

    private func makePanel() -> IceBarPanel {
        let panel = IceBarPanel()
        let host = NSHostingView(rootView: IceBarView(app: app))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        panel.onEscape = { [weak self] in self?.app.menuBar.hideAll() }
        return panel
    }

    private func position(_ panel: IceBarPanel, on screen: NSScreen, trigger: ShowTrigger) {
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        let menuBar = screen.menuBarFrame

        let anchorX: CGFloat
        let useMouse: Bool = switch app.settings.general.iceBarLocation {
        case .dynamic: trigger.isPointerTriggered || !app.menuBar.icon.isAddedToMenuBar
        case .mousePointer: true
        case .iceIcon: !app.menuBar.icon.isAddedToMenuBar
        }
        if useMouse {
            anchorX = Mouse.locationAppKit.x
        } else if let iconFrame = app.menuBar.icon.frame {
            anchorX = iconFrame.midX
        } else {
            anchorX = screen.frame.midX
        }

        var origin = CGPoint(x: anchorX - size.width / 2, y: menuBar.minY - size.height - 4)
        origin.x = origin.x.clamped(to: (screen.frame.minX + 6)...max(screen.frame.minX + 6, screen.frame.maxX - size.width - 6))
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    // MARK: Dismissal (IB-05)

    private func startDismissMonitors() {
        dismissMonitor?.stop()
        dismissMonitor = EventMonitor(mask: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isVisible else { return }
            if event.window === self.panel { return }
            if let iconWindow = self.app.menuBar.icon.window, event.windowNumber == iconWindow.windowNumber { return }
            if self.containsPointer(padding: 0) { return }
            // Clicks in the menu bar go to the show-on-click handler.
            if self.app.input.isPointerInMenuBar() { return }
            self.app.menuBar.hideAll()
        }
        dismissMonitor?.start()

        keyMonitor?.stop()
        keyMonitor = EventMonitor(mask: [.keyDown]) { [weak self] event in
            if event.keyCode == UInt16(KeyCodes.escape) {
                self?.app.menuBar.hideAll()
            }
        }
        keyMonitor?.start()
    }
}

/// A borderless, non-activating panel that floats below the menu bar.
final class IceBarPanel: NSPanel {
    var onEscape: (() -> Void)?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        level = .statusBar
        isFloatingPanel = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        setAccessibilityLabel("Ice Bar")
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
