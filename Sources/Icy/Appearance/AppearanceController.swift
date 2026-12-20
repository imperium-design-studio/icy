//
//  AppearanceController.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import SwiftUI

/// Keeps one overlay panel per screen in sync with the appearance
/// settings (AP-07, AP-10, AP-12).
@MainActor
@Observable
final class AppearanceController {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private var panels = [CGDirectDisplayID: OverlayPanel]()
    @ObservationIgnored private var observers = [NSObjectProtocol]()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var editorPanel: NSPanel?

    /// While set, the editor previews the other mode's style (AP-08).
    var isPreviewingOppositeMode = false {
        didSet { update() }
    }

    private(set) var isDarkMode = false

    init(app: AppModel) {
        self.app = app
    }

    func start() {
        isDarkMode = Self.systemIsDark()
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The app menus change width with the frontmost app.
            MainActor.assumeIsolated { self?.update() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isDarkMode = Self.systemIsDark()
                self.update()
            }
        })
        // Items come and go; shapes follow them. Cheap, and only runs
        // while a shape is drawn.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.app.settings.appearance.shapeKind != .none else { return }
                self.update()
            }
        }
        timer?.tolerance = 0.5
        update()
    }

    /// The style currently drawn, accounting for hold-to-preview.
    func activeStyle() -> AppearanceStyle {
        let dark = isPreviewingOppositeMode ? !isDarkMode : isDarkMode
        return app.settings.appearance.style(isDark: dark)
    }

    /// Whether appearance can be edited at all right now (AP-11).
    var canEdit: Bool {
        !app.systemMenuBar.isAutoHideEnabled
    }

    func update() {
        let configuration = app.settings.appearance
        let screens = NSScreen.screens
        let live = Set(screens.map(\.displayID))

        // Remove panels for disconnected displays.
        for (id, panel) in panels where !live.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }

        let shouldDraw = configuration.drawsAnything && !app.systemMenuBar.isMenuBarHiddenBySystem
        let style = activeStyle()
        let menuFrame = configuration.shapeKind == .none ? nil : AX.applicationMenuFrame()
        let activeDisplay = WindowServer.shared.activeMenuBarDisplay()

        for screen in screens {
            let id = screen.displayID
            // Never draw over full-screen spaces (AP-12).
            guard shouldDraw, !WindowServer.shared.isFullScreen(display: id), screen.menuBarHeight > 0 else {
                panels[id]?.orderOut(nil)
                continue
            }
            let panel = panels[id] ?? OverlayPanel(screen: screen)
            panels[id] = panel

            let screenBounds = CGDisplayBounds(id)
            var model = OverlayView.Model(
                configuration: configuration,
                style: style,
                applicationMenuFrame: nil,
                itemsFrame: nil,
                hasNotch: screen.hasNotch
            )
            if configuration.shapeKind != .none {
                // App menus are only reliable on the active menu bar display.
                if let menuFrame, id == activeDisplay || activeDisplay == nil, screenBounds.intersects(menuFrame) {
                    model.applicationMenuFrame = viewRect(fromCG: menuFrame, screen: screen)
                }
                if let items = itemsFrame(on: screenBounds) {
                    model.itemsFrame = viewRect(fromCG: items, screen: screen)
                }
            }
            panel.update(screen: screen, model: model)
            panel.orderFrontRegardless()
        }
    }

    /// The span of on-screen status items on a display.
    private func itemsFrame(on screenBounds: CGRect) -> CGRect? {
        let frames = WindowServer.shared.statusItemWindowIDs(onScreenOnly: true, activeSpaceOnly: true)
            .compactMap { WindowServer.shared.bounds(of: $0) }
            .filter { screenBounds.intersects($0) && $0.width < ControlItem.collapsedLength / 2 && $0.minX >= screenBounds.minX }
        guard let first = frames.first else { return nil }
        return frames.dropFirst().reduce(first) { $0.union($1) }
    }

    /// Converts a Core Graphics rect on a screen to overlay view coordinates.
    private func viewRect(fromCG rect: CGRect, screen: NSScreen) -> CGRect {
        let appKit = NSScreen.appKitRect(fromCG: rect)
        let menuBar = screen.menuBarFrame
        return CGRect(
            x: appKit.minX - menuBar.minX,
            y: appKit.minY - menuBar.minY + OverlayPanel.shadowAllowance,
            width: appKit.width,
            height: appKit.height
        )
    }

    private static func systemIsDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    // MARK: Editor

    /// Opens the appearance editor in a floating panel, from the secondary
    /// context menu.
    func showEditorPanel() {
        let panel = editorPanel ?? {
            let panel = NSPanel(
                contentRect: CGRect(x: 0, y: 0, width: 520, height: 560),
                styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                backing: .buffered,
                defer: true
            )
            panel.title = "Menu Bar Appearance"
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.contentView = NSHostingView(rootView: AppearanceEditor(app: app).frame(width: 520, height: 560))
            return panel
        }()
        editorPanel = panel
        if let screen = NSScreen.activeMenuBarScreen {
            panel.setFrameTopLeftPoint(CGPoint(x: screen.visibleFrame.midX - 260, y: screen.visibleFrame.maxY - 10))
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// AP-09: back to defaults.
    func reset() {
        app.settings.appearance = .defaults
        update()
    }
}
