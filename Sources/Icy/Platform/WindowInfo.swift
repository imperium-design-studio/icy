//
//  WindowInfo.swift
//  Icy
//

import AppKit

/// A snapshot of a window's public properties.
struct WindowInfo: Hashable, Sendable {
    let windowID: CGWindowID
    let ownerPID: pid_t
    let ownerName: String?
    let title: String?
    let bounds: CGRect
    let layer: Int
    let isOnScreen: Bool

    init?(dictionary: [String: Any]) {
        guard
            let id = dictionary[kCGWindowNumber as String] as? CGWindowID,
            let pid = dictionary[kCGWindowOwnerPID as String] as? pid_t,
            let boundsDictionary = dictionary[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsDictionary)
        else {
            return nil
        }
        self.windowID = id
        self.ownerPID = pid
        self.ownerName = dictionary[kCGWindowOwnerName as String] as? String
        self.title = dictionary[kCGWindowName as String] as? String
        self.bounds = bounds
        self.layer = dictionary[kCGWindowLayer as String] as? Int ?? 0
        self.isOnScreen = dictionary[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    var owningApplication: NSRunningApplication? {
        NSRunningApplication(processIdentifier: ownerPID)
    }

    /// Describes specific windows, in the order given.
    static func windows(for ids: [CGWindowID]) -> [WindowInfo] {
        if let array = windowArray(ids),
           let list = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] {
            let windows = list.compactMap(WindowInfo.init(dictionary:))
            if !windows.isEmpty || ids.isEmpty { return windows }
        }
        // Fall back to the full public list, keeping the requested order.
        guard !ids.isEmpty,
              let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
        else {
            return []
        }
        let byID = Dictionary(
            all.compactMap(WindowInfo.init(dictionary:)).map { ($0.windowID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return ids.compactMap { byID[$0] }
    }

    /// Describes every on-screen window, front to back.
    static func onScreenWindows() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap(WindowInfo.init(dictionary:))
    }

    /// Describes every on-screen window including desktop elements such
    /// as the wallpaper.
    static func allOnScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap(WindowInfo.init(dictionary:))
    }

    /// The window that draws the menu bar background on a display.
    static func menuBarWindow(in windows: [WindowInfo], display: CGDirectDisplayID) -> WindowInfo? {
        let displayBounds = CGDisplayBounds(display)
        return windows.first { window in
            window.layer == Int(CGWindowLevelForKey(.mainMenuWindow))
                && window.title == "Menubar"
                && displayBounds.contains(window.bounds.origin)
        }
    }

    /// The desktop wallpaper window on a display.
    static func wallpaperWindow(in windows: [WindowInfo], display: CGDirectDisplayID) -> WindowInfo? {
        let displayBounds = CGDisplayBounds(display)
        return windows.first { window in
            window.title?.hasPrefix("Wallpaper") == true
                && window.layer < Int(CGWindowLevelForKey(.normalWindow))
                && displayBounds.intersects(window.bounds)
        }
    }

    /// A CFArray of window IDs in the form the CGWindowList functions take.
    static func windowArray(_ ids: [CGWindowID]) -> CFArray? {
        var pointers: [UnsafeRawPointer?] = ids.compactMap { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard !pointers.isEmpty else { return nil }
        return CFArrayCreate(nil, &pointers, pointers.count, nil)
    }
}
