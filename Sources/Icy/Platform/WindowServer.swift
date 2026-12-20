//
//  WindowServer.swift
//  Icy
//
//  The only file that declares private WindowServer (CGS) functions.
//  Everything else goes through `WindowServer`, which can be replaced
//  by a mock conforming to `WindowServerClient`.
//

import AppKit
import CoreGraphics

// MARK: - Private declarations

typealias CGSConnectionID = Int32
typealias CGSSpaceID = UInt64

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSGetActiveSpace")
private func CGSGetActiveSpace(_ cid: CGSConnectionID) -> CGSSpaceID

@_silgen_name("CGSSpaceGetType")
private func CGSSpaceGetType(_ cid: CGSConnectionID, _ space: CGSSpaceID) -> UInt32

@_silgen_name("CGSManagedDisplayGetCurrentSpace")
private func CGSManagedDisplayGetCurrentSpace(_ cid: CGSConnectionID, _ display: CFString) -> CGSSpaceID

@_silgen_name("CGSCopyActiveMenuBarDisplayIdentifier")
private func CGSCopyActiveMenuBarDisplayIdentifier(_ cid: CGSConnectionID) -> Unmanaged<CFString>?

@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ cid: CGSConnectionID, _ mask: UInt32, _ windows: CFArray) -> Unmanaged<CFArray>?

@_silgen_name("CGSGetWindowCount")
private func CGSGetWindowCount(_ cid: CGSConnectionID, _ target: CGSConnectionID, _ count: inout Int32) -> CGError

@_silgen_name("CGSGetProcessMenuBarWindowList")
private func CGSGetProcessMenuBarWindowList(
    _ cid: CGSConnectionID,
    _ target: CGSConnectionID,
    _ capacity: Int32,
    _ list: UnsafeMutablePointer<CGWindowID>,
    _ count: inout Int32
) -> CGError

@_silgen_name("CGSGetOnScreenWindowCount")
private func CGSGetOnScreenWindowCount(_ cid: CGSConnectionID, _ target: CGSConnectionID, _ count: inout Int32) -> CGError

@_silgen_name("CGSGetOnScreenWindowList")
private func CGSGetOnScreenWindowList(
    _ cid: CGSConnectionID,
    _ target: CGSConnectionID,
    _ capacity: Int32,
    _ list: UnsafeMutablePointer<CGWindowID>,
    _ count: inout Int32
) -> CGError

@_silgen_name("CGSGetScreenRectForWindow")
private func CGSGetScreenRectForWindow(_ cid: CGSConnectionID, _ window: CGWindowID, _ rect: inout CGRect) -> CGError

@_silgen_name("CGSGetWindowLevel")
private func CGSGetWindowLevel(_ cid: CGSConnectionID, _ window: CGWindowID, _ level: inout CGWindowLevel) -> CGError

// MARK: - Client protocol

/// Window server queries Icy needs that have no public API.
protocol WindowServerClient: Sendable {
    /// Every menu bar window (app menus and status items) across all
    /// processes, front to back.
    func menuBarWindowIDs() -> [CGWindowID]
    /// Every on-screen window.
    func onScreenWindowIDs() -> Set<CGWindowID>
    /// A window's frame in global top-left-origin coordinates.
    func bounds(of window: CGWindowID) -> CGRect?
    /// A window's level.
    func level(of window: CGWindowID) -> CGWindowLevel?
    /// The active space on the display that owns the menu bar.
    func activeSpace() -> CGSSpaceID
    /// Whether a space is a full-screen space.
    func isFullScreen(space: CGSSpaceID) -> Bool
    /// The spaces a window appears on.
    func spaces(for window: CGWindowID) -> [CGSSpaceID]
    /// The display showing the active menu bar.
    func activeMenuBarDisplay() -> CGDirectDisplayID?
    /// The space currently shown on a display.
    func currentSpace(for display: CGDirectDisplayID) -> CGSSpaceID?
}

extension WindowServerClient {
    /// Status item windows only: menu bar windows that aren't the main
    /// menu (app menus) itself.
    func statusItemWindowIDs(onScreenOnly: Bool, activeSpaceOnly: Bool) -> [CGWindowID] {
        let mainMenuLevel = CGWindowLevelForKey(.mainMenuWindow)
        let onScreen = onScreenOnly ? onScreenWindowIDs() : nil
        let space = activeSpaceOnly ? activeSpace() : nil
        return menuBarWindowIDs().filter { id in
            if let onScreen, !onScreen.contains(id) { return false }
            if let space, !spaces(for: id).contains(space) { return false }
            return level(of: id) != mainMenuLevel
        }
    }

    /// Whether the active space is a full-screen space.
    func isActiveSpaceFullScreen() -> Bool {
        isFullScreen(space: activeSpace())
    }

    /// Whether the space on a display is a full-screen space.
    func isFullScreen(display: CGDirectDisplayID) -> Bool {
        guard let space = currentSpace(for: display) else { return false }
        return isFullScreen(space: space)
    }
}

// MARK: - Live implementation

struct LiveWindowServer: WindowServerClient {
    private var connection: CGSConnectionID { CGSMainConnectionID() }

    private func windowCount() -> Int32 {
        var count: Int32 = 0
        _ = CGSGetWindowCount(connection, 0, &count)
        return count
    }

    func menuBarWindowIDs() -> [CGWindowID] {
        var capacity = windowCount()
        var ids = [CGWindowID]()
        var error = CGError.success
        if capacity > 0 {
            var list = [CGWindowID](repeating: 0, count: Int(capacity))
            error = CGSGetProcessMenuBarWindowList(connection, 0, capacity, &list, &capacity)
            if error == .success {
                ids = Array(list.prefix(Int(max(capacity, 0))))
            }
        }
        let total = windowCount()
        // On macOS 27 the private call can return only the main menu window
        // and none of the status items. Merge in the status item windows the
        // public window list shows, keeping the private order first.
        let (fallback, stripLayers) = Self.publicStatusItemWindows()
        var seen = Set(ids)
        let merged = ids + fallback.filter { seen.insert($0).inserted }
        WindowServerDiagnostics.record(
            "private list: \(ids.count) of \(total) windows (error \(error.rawValue)); "
                + "public status items: \(fallback.count); menu bar strip layers: \(stripLayers)"
        )
        return merged
    }

    /// Status item windows found through the public CGWindowList API,
    /// plus a summary of every window layer seen in the menu bar strip.
    static func publicStatusItemWindows() -> ([CGWindowID], String) {
        guard let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else {
            return ([], "none")
        }
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let mainMenuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let displayTops = NSScreen.screens.map { CGDisplayBounds($0.displayID).minY }
        // Menu bars are 24 to 38 points tall, depending on the display.
        let maxHeight: CGFloat = 50
        var layerCounts = [Int: Int]()
        let ids = list.compactMap { info -> CGWindowID? in
            guard
                let id = info[kCGWindowNumber as String] as? CGWindowID,
                let layer = info[kCGWindowLayer as String] as? Int,
                let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                bounds.height > 0, bounds.height <= maxHeight, bounds.width < 800,
                displayTops.contains(where: { abs($0 - bounds.minY) <= 2 })
            else {
                return nil
            }
            layerCounts[layer, default: 0] += 1
            guard layer != mainMenuLevel, layer == statusLevel else { return nil }
            return id
        }
        let summary = layerCounts.isEmpty
            ? "none"
            : layerCounts.sorted { $0.key < $1.key }.map { "\($0.key)x\($0.value)" }.joined(separator: " ")
        return (ids, summary)
    }

    func onScreenWindowIDs() -> Set<CGWindowID> {
        var capacity: Int32 = 0
        _ = CGSGetOnScreenWindowCount(connection, 0, &capacity)
        guard capacity > 0 else { return [] }
        var list = [CGWindowID](repeating: 0, count: Int(capacity))
        let error = CGSGetOnScreenWindowList(connection, 0, capacity, &list, &capacity)
        guard error == .success else { return [] }
        return Set(list.prefix(Int(capacity)))
    }

    func bounds(of window: CGWindowID) -> CGRect? {
        var rect = CGRect.zero
        return CGSGetScreenRectForWindow(connection, window, &rect) == .success ? rect : nil
    }

    func level(of window: CGWindowID) -> CGWindowLevel? {
        var level: CGWindowLevel = 0
        return CGSGetWindowLevel(connection, window, &level) == .success ? level : nil
    }

    func activeSpace() -> CGSSpaceID {
        CGSGetActiveSpace(connection)
    }

    func isFullScreen(space: CGSSpaceID) -> Bool {
        // Space type 4 is a full-screen space; 0 is a regular desktop.
        CGSSpaceGetType(connection, space) == 4
    }

    func spaces(for window: CGWindowID) -> [CGSSpaceID] {
        // Mask: current, other and user spaces.
        let mask: UInt32 = (1 << 0) | (1 << 1) | (1 << 2)
        let array = [NSNumber(value: window)] as CFArray
        guard let result = CGSCopySpacesForWindows(connection, mask, array)?.takeRetainedValue() as? [NSNumber] else {
            return []
        }
        return result.map(\.uint64Value)
    }

    func currentSpace(for display: CGDirectDisplayID) -> CGSSpaceID? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }
        let space = CGSManagedDisplayGetCurrentSpace(connection, string)
        return space == 0 ? nil : space
    }

    func activeMenuBarDisplay() -> CGDirectDisplayID? {
        guard let identifier = CGSCopyActiveMenuBarDisplayIdentifier(connection)?.takeRetainedValue() as String? else {
            return nil
        }
        return NSScreen.screens.first { screen in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(screen.displayID)?.takeRetainedValue() else {
                return false
            }
            return (CFUUIDCreateString(nil, uuid) as String?) == identifier
        }?.displayID
    }
}

/// The last description of how the menu bar window list was read, shown
/// when the layout editor can't load.
enum WindowServerDiagnostics {
    nonisolated(unsafe) private(set) static var summary = "not read yet"

    static func record(_ text: String) {
        summary = text
    }
}

/// The shared client. Tests and previews can swap it.
enum WindowServer {
    nonisolated(unsafe) static var shared: any WindowServerClient = LiveWindowServer()
}
