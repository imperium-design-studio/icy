//
//  ScreenHelpers.swift
//  Icy
//

import AppKit

extension NSScreen {
    /// The Core Graphics display ID.
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Whether the screen has a camera housing in the menu bar.
    var hasNotch: Bool {
        safeAreaInsets.top > 0 && auxiliaryTopLeftArea != nil
    }

    /// The notch's frame in AppKit coordinates.
    var notchFrame: CGRect? {
        guard hasNotch, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else {
            return nil
        }
        return CGRect(x: left.maxX, y: left.minY, width: right.minX - left.maxX, height: left.height)
    }

    /// The menu bar's height on this screen. Zero when the menu bar is
    /// hidden (full screen or auto-hide).
    var menuBarHeight: CGFloat {
        frame.maxY - visibleFrame.maxY
    }

    /// The menu bar's frame in AppKit coordinates. Uses the system
    /// menu bar thickness when the visible frame doesn't reveal it.
    var menuBarFrame: CGRect {
        let height = menuBarHeight > 0 ? menuBarHeight : NSStatusBar.system.thickness
        return CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }

    /// The screen under the mouse pointer.
    static var screenWithMouse: NSScreen? {
        let location = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    /// The screen showing the active menu bar.
    static var activeMenuBarScreen: NSScreen? {
        if let id = WindowServer.shared.activeMenuBarDisplay(),
           let screen = screens.first(where: { $0.displayID == id }) {
            return screen
        }
        return main
    }

    /// Converts a top-left-origin global rect (Core Graphics) to AppKit's
    /// bottom-left-origin coordinates.
    static func appKitRect(fromCG rect: CGRect) -> CGRect {
        let primaryHeight = screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts an AppKit point to Core Graphics coordinates.
    static func cgPoint(fromAppKit point: CGPoint) -> CGPoint {
        let primaryHeight = screens.first?.frame.height ?? 0
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

enum Mouse {
    /// The pointer location in Core Graphics coordinates.
    static var locationCG: CGPoint? {
        CGEvent(source: nil)?.location
    }

    /// The pointer location in AppKit coordinates.
    static var locationAppKit: CGPoint {
        NSEvent.mouseLocation
    }

    /// Moves the pointer without generating events.
    static func warp(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Whether any mouse button is down.
    static var isButtonDown: Bool {
        NSEvent.pressedMouseButtons != 0
    }
}
