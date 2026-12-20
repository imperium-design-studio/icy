//
//  ControlItem.swift
//  Icy
//

import AppKit
import IcyCore

/// One of Icy's own status items: the Icy icon or a section divider.
///
/// Sections hide the way Ice hides them, since there is still no public
/// API for it: a collapsed divider grows to a huge length, which pushes
/// every item left of it off the screen.
@MainActor
final class ControlItem {
    enum State {
        /// The section this item controls is shown.
        case showingSection
        /// The section this item controls is hidden.
        case hidingSection
    }

    /// Length of a collapsed divider. Wide enough to push items past the
    /// left edge of the widest display.
    static let collapsedLength: CGFloat = 10_000

    let role: ControlItemRole
    private let statusItem: NSStatusItem
    /// The constraint that keeps a status item from shrinking to zero.
    /// Deactivated to make a divider invisible without removing it, since
    /// section membership is computed from the dividers' positions.
    private let minimumWidthConstraint: NSLayoutConstraint?

    var onPrimaryClick: ((NSEvent.ModifierFlags) -> Void)?
    var onSecondaryClick: (() -> Void)?

    private(set) var state = State.hidingSection

    init(role: ControlItemRole) {
        self.role = role
        Self.preflight(role)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = role.autosaveName
        statusItem.behavior = []

        if let button = statusItem.button,
           let constraints = button.window?.contentView?.constraintsAffectingLayout(for: .horizontal) {
            minimumWidthConstraint = constraints.first { $0.secondItem === button.superview }
        } else {
            minimumWidthConstraint = nil
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            button.setAccessibilityLabel(role.displayName)
        }
    }

    /// Sets a starting position the first time an item is created, so the
    /// icon and hidden divider appear at the right end of the menu bar,
    /// next to each other, and the always-hidden divider appears left of
    /// existing items.
    private static func preflight(_ role: ControlItemRole) {
        let defaults = UserDefaults.standard
        let positionKey = "NSStatusItem Preferred Position \(role.autosaveName)"
        if defaults.object(forKey: positionKey) == nil {
            switch role {
            case .icon: defaults.set(0, forKey: positionKey)
            case .hiddenDivider: defaults.set(1, forKey: positionKey)
            case .alwaysHiddenDivider: break
            }
        }
        let visibleKey = "NSStatusItem Visible \(role.autosaveName)"
        if defaults.object(forKey: visibleKey) == nil {
            defaults.set(true, forKey: visibleKey)
        }
    }

    // MARK: Window

    var window: NSWindow? { statusItem.button?.window }

    /// The window's number as Icy's process sees it. From macOS 26 the
    /// real status item window lives in Control Center, so this is not a
    /// window server ID and can be larger than `CGWindowID` holds. Use
    /// `MenuBarController.controlItemWindows` to find the server window.
    var localWindowNumber: Int? {
        window?.windowNumber
    }

    /// The item's frame in global top-left-origin (Core Graphics)
    /// coordinates, for matching against window server windows.
    var cgFrame: CGRect? {
        guard let frame else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The item's frame in AppKit coordinates.
    var frame: CGRect? { window?.frame }

    var screen: NSScreen? { window?.screen }

    /// Whether the item is in the menu bar at all.
    var isAddedToMenuBar: Bool { statusItem.isVisible }

    /// Adds or removes the item. Removing an item normally erases its
    /// saved position, so the position is kept and restored.
    func setAddedToMenuBar(_ added: Bool) {
        guard statusItem.isVisible != added else { return }
        let key = "NSStatusItem Preferred Position \(role.autosaveName)"
        let position = UserDefaults.standard.object(forKey: key)
        statusItem.isVisible = added
        if let position {
            UserDefaults.standard.set(position, forKey: key)
        }
    }

    // MARK: Appearance

    struct Appearance {
        var icon: NSImage?
        var dividerStyle: SectionDividerStyle
        /// Shows a thin marker while the user Command-drags items.
        var isUserDragging: Bool
        var showAllSectionsOnDrag: Bool
    }

    func update(state: State, appearance: Appearance) {
        self.state = state
        guard let button = statusItem.button else { return }
        button.title = ""
        button.image = nil
        button.appearsDisabled = false

        switch role {
        case .icon:
            setVisibleWidth(true)
            statusItem.length = NSStatusItem.variableLength
            button.image = appearance.icon
        case .hiddenDivider, .alwaysHiddenDivider:
            switch state {
            case .hidingSection:
                setVisibleWidth(true)
                statusItem.length = Self.collapsedLength
                button.appearsDisabled = true
                button.isHighlighted = false
            case .showingSection:
                switch appearance.dividerStyle {
                case .chevron:
                    setVisibleWidth(true)
                    statusItem.length = NSStatusItem.variableLength
                    let name = role == .hiddenDivider ? "chevron.compact.left" : "chevron.left.2"
                    let image = NSImage(systemSymbolName: name, accessibilityDescription: role.displayName)
                    image?.isTemplate = true
                    button.image = image?.withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
                case .none:
                    let marker = appearance.isUserDragging && appearance.showAllSectionsOnDrag
                    setVisibleWidth(false, markerWidth: marker ? 3 : 0)
                    if marker { button.title = "|" }
                    button.isHighlighted = false
                }
            }
        }
    }

    private func setVisibleWidth(_ visible: Bool, markerWidth: CGFloat = 0) {
        if visible {
            minimumWidthConstraint?.isActive = true
        } else {
            minimumWidthConstraint?.isActive = false
            statusItem.length = markerWidth
            if let window {
                var size = window.frame.size
                size.width = max(markerWidth, 1)
                window.setContentSize(size)
            }
        }
    }

    // MARK: Diagnostics

    /// The status item's length, for the macOS 27 hiding test.
    var length: CGFloat {
        get { statusItem.length }
        set {
            minimumWidthConstraint?.isActive = true
            statusItem.length = newValue
        }
    }

    // MARK: Menu

    /// Shows a menu from the item's button.
    func popUp(_ menu: NSMenu) {
        guard let button = statusItem.button else { return }
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }

    @objc private func handleClick() {
        guard let event = NSApp.currentEvent else { return }
        switch event.type {
        case .leftMouseDown:
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .control {
                onSecondaryClick?()
            } else {
                onPrimaryClick?(flags)
            }
        case .rightMouseUp:
            onSecondaryClick?()
        default:
            break
        }
    }
}
