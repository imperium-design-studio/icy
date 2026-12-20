//
//  MenuBarController.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import os

/// What caused a section to be shown. Decides where a dynamic Ice Bar
/// appears and whether hover rules apply.
enum ShowTrigger {
    case iconClick
    case hotkey
    case menu
    case emptyAreaClick
    case hover
    case scroll
    case search

    /// Whether the user's pointer started it.
    var isPointerTriggered: Bool {
        switch self {
        case .emptyAreaClick, .hover, .scroll: true
        case .iconClick, .hotkey, .menu, .search: false
        }
    }
}

/// Owns Icy's status items and which sections are shown.
@MainActor
@Observable
final class MenuBarController {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored let icon = ControlItem(role: .icon)
    @ObservationIgnored let hiddenDivider = ControlItem(role: .hiddenDivider)
    @ObservationIgnored let alwaysHiddenDivider = ControlItem(role: .alwaysHiddenDivider)
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "MenuBar")

    /// Sections currently expanded in the menu bar (not in the Ice Bar).
    private(set) var expandedSections = Set<SectionName>()
    /// Whether the user is Command-dragging items in the real menu bar.
    var isUserDragging = false {
        didSet { if isUserDragging != oldValue { applyState() } }
    }
    /// Whether Icy activated itself to cover the frontmost app's menus.
    private(set) var isHidingApplicationMenus = false
    @ObservationIgnored private var appToReactivate: NSRunningApplication?
    /// Whether show-on-hover is allowed. Clicking an empty area of the
    /// menu bar disables it until the sections hide again, so a click
    /// to hide isn't undone by the pointer still hovering.
    var showOnHoverAllowed = true

    init(app: AppModel) {
        self.app = app
        icon.onPrimaryClick = { [weak self] flags in self?.handleIconClick(flags) }
        icon.onSecondaryClick = { [weak self] in self?.showIcyMenu() }
        for divider in [hiddenDivider, alwaysHiddenDivider] {
            divider.onPrimaryClick = { [weak self] _ in self?.toggle(.hidden, trigger: .iconClick) }
            divider.onSecondaryClick = { [weak self] in self?.showIcyMenu() }
        }
    }

    var controlItems: [ControlItem] { [icon, hiddenDivider, alwaysHiddenDivider] }

    /// Window server IDs of the control items, for the item store.
    ///
    /// Status item windows are matched by frame: from macOS 26 they're
    /// hosted by Control Center, so the window numbers AppKit reports in
    /// Icy's process aren't window server IDs.
    var controlItemWindows: [CGWindowID: ControlItemRole] {
        let server = WindowServer.shared
        let candidates = server.statusItemWindowIDs(onScreenOnly: false, activeSpaceOnly: false)
            .compactMap { id in server.bounds(of: id).map { (id, $0) } }
        var result = [CGWindowID: ControlItemRole]()
        for item in controlItems where item.isAddedToMenuBar {
            // A window number that is a real server window wins.
            if let number = item.localWindowNumber, let id = CGWindowID(exactly: number),
               candidates.contains(where: { $0.0 == id }) {
                result[id] = item.role
                continue
            }
            guard let frame = item.cgFrame else { continue }
            let match = candidates
                .filter { result[$0.0] == nil }
                .min { lhs, rhs in Self.distance(lhs.1, frame) < Self.distance(rhs.1, frame) }
            if let match, Self.distance(match.1, frame) <= 2 {
                result[match.0] = item.role
            }
        }
        return result
    }

    /// AppKit's frames for the control items that are in the menu bar.
    var controlItemFrames: [ControlItemRole: CGRect] {
        var result = [ControlItemRole: CGRect]()
        for item in controlItems where item.isAddedToMenuBar {
            if let frame = item.cgFrame { result[item.role] = frame }
        }
        return result
    }

    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        abs(a.midX - b.midX) + abs(a.midY - b.midY) + abs(a.width - b.width)
    }

    // MARK: State

    func isEnabled(_ section: SectionName) -> Bool {
        switch section {
        case .visible, .hidden: true
        case .alwaysHidden: app.settings.advanced.enableAlwaysHiddenSection
        }
    }

    /// Whether a section's items can be seen, in the menu bar or the Ice Bar.
    func isShown(_ section: SectionName) -> Bool {
        if section == .visible { return true }
        if expandedSections.contains(section) { return true }
        return app.iceBar.isVisible && app.iceBar.section == section
    }

    var hasShownSection: Bool {
        isShown(.hidden) || isShown(.alwaysHidden)
    }

    /// Applies settings and section state to the status items.
    func applyState() {
        let settings = app.settings
        icon.setAddedToMenuBar(settings.general.showIcyIcon)
        alwaysHiddenDivider.setAddedToMenuBar(settings.advanced.enableAlwaysHiddenSection)

        let dragExpand = isUserDragging && settings.advanced.showAllSectionsOnCommandDrag
        let appearance = ControlItem.Appearance(
            icon: IconProvider.image(for: settings.general, sectionShown: hasShownSection),
            dividerStyle: settings.advanced.sectionDividerStyle,
            isUserDragging: isUserDragging,
            showAllSectionsOnDrag: settings.advanced.showAllSectionsOnCommandDrag
        )
        icon.update(state: hasShownSection ? .showingSection : .hidingSection, appearance: appearance)
        let hiddenExpanded = dragExpand || expandedSections.contains(.hidden) || expandedSections.contains(.alwaysHidden)
        hiddenDivider.update(state: hiddenExpanded ? .showingSection : .hidingSection, appearance: appearance)
        let alwaysExpanded = dragExpand || expandedSections.contains(.alwaysHidden)
        alwaysHiddenDivider.update(state: alwaysExpanded ? .showingSection : .hidingSection, appearance: appearance)
    }

    // MARK: Show and hide

    func toggle(_ section: SectionName, trigger: ShowTrigger) {
        if isShown(section) {
            hide(section)
        } else {
            show(section, trigger: trigger)
        }
    }

    func show(_ section: SectionName, trigger: ShowTrigger) {
        guard section != .visible, isEnabled(section) else { return }
        if app.settings.general.useIceBar, trigger != .search {
            expandedSections.removeAll()
            applyState()
            app.iceBar.show(section: section, trigger: trigger)
        } else {
            app.iceBar.close()
            // Showing always-hidden implies showing hidden.
            expandedSections.insert(.hidden)
            if section == .alwaysHidden { expandedSections.insert(.alwaysHidden) }
            applyState()
            scheduleApplicationMenuCheck()
        }
        app.rehide.sectionsDidShow()
        Task { await app.items.refresh() }
    }

    func hide(_ section: SectionName) {
        switch section {
        case .visible:
            return
        case .hidden:
            // Hiding hidden hides everything.
            hideAll()
        case .alwaysHidden:
            if app.iceBar.section == .alwaysHidden { app.iceBar.close() }
            expandedSections.remove(.alwaysHidden)
            applyState()
            if !hasShownSection { didHideAll() }
        }
    }

    func hideAll() {
        app.iceBar.close()
        guard !expandedSections.isEmpty || isHidingApplicationMenus else {
            didHideAll()
            return
        }
        expandedSections.removeAll()
        applyState()
        didHideAll()
    }

    private func didHideAll() {
        showOnHoverAllowed = true
        app.rehide.sectionsDidHide()
        if isHidingApplicationMenus {
            showApplicationMenus()
        }
    }

    private func handleIconClick(_ flags: NSEvent.ModifierFlags) {
        if flags.contains(.option), isEnabled(.alwaysHidden) {
            toggle(.alwaysHidden, trigger: .iconClick)
        } else {
            toggle(.hidden, trigger: .iconClick)
        }
    }

    // MARK: Application menus (MB-11)

    /// After the items lay out, checks whether the leftmost shown item now
    /// overlaps the frontmost app's menus, and covers them if so.
    private func scheduleApplicationMenuCheck() {
        guard app.settings.advanced.hideApplicationMenus,
              !app.systemMenuBar.isMenuBarHiddenBySystem,
              !WindowServer.shared.isActiveSpaceFullScreen(),
              !app.isSettingsWindowVisible
        else {
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !expandedSections.isEmpty, let menuFrame = AX.applicationMenuFrame() else { return }
            let screenBounds = CGDisplayBounds(NSScreen.activeMenuBarScreen?.displayID ?? CGMainDisplayID())
            let ids = WindowServer.shared.statusItemWindowIDs(onScreenOnly: true, activeSpaceOnly: true)
            let leftmost = ids
                .compactMap { WindowServer.shared.bounds(of: $0) }
                .filter { screenBounds.intersects($0) && $0.width < ControlItem.collapsedLength / 2 }
                .map(\.minX)
                .min()
            if let leftmost, leftmost <= menuFrame.maxX {
                hideApplicationMenus()
            }
        }
    }

    func hideApplicationMenus() {
        guard !isHidingApplicationMenus else { return }
        logger.info("Hiding application menus")
        appToReactivate = NSWorkspace.shared.frontmostApplication
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        isHidingApplicationMenus = true
    }

    func showApplicationMenus() {
        guard isHidingApplicationMenus else { return }
        logger.info("Showing application menus")
        NSApp.setActivationPolicy(.accessory)
        if let previous = appToReactivate, !previous.isTerminated {
            previous.activate(options: [])
        }
        appToReactivate = nil
        isHidingApplicationMenus = false
    }

    func toggleApplicationMenus() {
        if isHidingApplicationMenus {
            showApplicationMenus()
        } else {
            hideApplicationMenus()
        }
    }

    // MARK: Menus (MB-05, MB-12)

    func showIcyMenu() {
        let menu = NSMenu(title: "Icy")
        menu.autoenablesItems = false

        menu.addItem(actionItem("Icy Settings…", key: ",") { [weak self] in self?.app.openSettings() })
        menu.addItem(.separator())

        let search = actionItem("Search Menu Bar Items") { [weak self] in self?.app.search.show() }
        if let combination = app.settings.hotkeys.bindings[.searchMenuBarItems] {
            HotkeyCenter.apply(combination, to: search)
        }
        menu.addItem(search)
        menu.addItem(.separator())

        for section in [SectionName.hidden, .alwaysHidden] where isEnabled(section) {
            let verb = isShown(section) ? "Hide" : "Show"
            let item = actionItem("\(verb) \(section.displayName) Section") { [weak self] in
                self?.toggle(section, trigger: .menu)
            }
            if let combination = app.settings.hotkeys.bindings[section == .hidden ? .toggleHiddenSection : .toggleAlwaysHiddenSection] {
                HotkeyCenter.apply(combination, to: item)
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(actionItem("Quit Icy", key: "q") { NSApp.terminate(nil) })

        if icon.isAddedToMenuBar {
            icon.popUp(menu)
        } else {
            menu.popUp(positioning: nil, at: Mouse.locationAppKit, in: nil)
        }
    }

    func showSecondaryContextMenu(at point: CGPoint) {
        let menu = NSMenu(title: "Icy")
        menu.addItem(actionItem("Edit Menu Bar Appearance…") { [weak self] in self?.app.appearance.showEditorPanel() })
        menu.addItem(.separator())
        menu.addItem(actionItem("Icy Settings…", key: ",") { [weak self] in self?.app.openSettings() })
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    private func actionItem(_ title: String, key: String = "", action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, keyEquivalent: key, action: action)
        return item
    }
}

/// A menu item that runs a closure.
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, keyEquivalent: String, action: @escaping @MainActor () -> Void) {
        self.handler = action
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        self.target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}
