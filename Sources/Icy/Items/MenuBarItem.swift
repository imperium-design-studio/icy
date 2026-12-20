//
//  MenuBarItem.swift
//  Icy
//

import AppKit
import IcyCore

/// A status item window in the menu bar, from any app.
struct MenuBarItem: Hashable, Sendable, Identifiable {
    /// The item's window.
    let windowID: CGWindowID
    /// A stable identifier used for persistence and search.
    let tag: ItemTag
    /// The process that owns the window. On macOS 26 and later this is
    /// Control Center for every item.
    let ownerPID: pid_t
    /// The process whose status item this is, when known.
    let sourcePID: pid_t?
    /// The window's frame in global top-left-origin coordinates.
    let bounds: CGRect
    /// Whether the item is one of Icy's own control items.
    let controlItem: ControlItemRole?

    var id: CGWindowID { windowID }

    /// Whether the item was found through Accessibility and has a
    /// stand-in ID instead of a real window (macOS 27).
    var hasSyntheticWindowID: Bool { windowID >= 0xF000_0000 }

    var isMovable: Bool { tag.isMovable && controlItem == nil }
    var canBeHidden: Bool { tag.canBeHidden }

    var sourceApplication: NSRunningApplication? {
        sourcePID.flatMap(NSRunningApplication.init(processIdentifier:))
    }

    /// The name of the app the item belongs to.
    var appName: String {
        if controlItem != nil { return "Icy" }
        if let app = sourceApplication {
            return app.localizedName ?? app.bundleIdentifier ?? tag.namespace
        }
        return tag.fallbackDisplayName
    }

    /// A user-facing name for the item: the app's name, or for Apple's
    /// own items a readable version of the window title.
    var displayName: String {
        if let controlItem { return controlItem.displayName }
        let systemNamespaces: Set<String> = [
            ItemTag.controlCenterNamespace,
            ItemTag.systemUIServerNamespace,
            "com.apple.TextInputMenuAgent",
            "com.apple.weather.menu",
            "com.apple.Passwords.MenuBarExtra",
        ]
        if systemNamespaces.contains(tag.namespace), !tag.title.isEmpty, !tag.title.hasPrefix("Item-") {
            var name = tag.fallbackDisplayName
            if let range = name.range(of: "Menu", options: .backwards), range.upperBound != name.startIndex,
               tag.namespace != ItemTag.controlCenterNamespace {
                name = String(name[..<range.lowerBound])
            }
            return name.trimmingCharacters(in: .whitespaces).isEmpty ? appName : name
        }
        return appName
    }

    /// The current frame, read fresh from the window server.
    var currentBounds: CGRect? {
        hasSyntheticWindowID ? bounds : WindowServer.shared.bounds(of: windowID)
    }
}

/// Icy's own status items.
enum ControlItemRole: String, CaseIterable, Sendable {
    /// The Icy icon. Toggles the hidden section.
    case icon = "Icy.Icon"
    /// The divider at the left edge of the visible section.
    case hiddenDivider = "Icy.HiddenDivider"
    /// The divider at the left edge of the hidden section.
    case alwaysHiddenDivider = "Icy.AlwaysHiddenDivider"

    var autosaveName: String { rawValue }

    var displayName: String {
        switch self {
        case .icon: "Icy"
        case .hiddenDivider: "Hidden section divider"
        case .alwaysHiddenDivider: "Always-hidden section divider"
        }
    }

    /// The section whose left edge this divider marks.
    var section: SectionName {
        switch self {
        case .icon: .visible
        case .hiddenDivider: .hidden
        case .alwaysHiddenDivider: .alwaysHidden
        }
    }
}
