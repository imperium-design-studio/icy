//
//  MenuBarColorSampler.swift
//  Icy
//

import AppKit

/// Samples the average color of the menu bar so the Ice Bar can blend in
/// (IB-04). Composites the menu bar window over the wallpaper, since on
/// macOS 26 and later the menu bar is mostly transparent.
enum MenuBarColorSampler {
    struct Sample: Equatable {
        var color: NSColor
        var isBright: Bool
    }

    static func sample(for screen: NSScreen) -> Sample? {
        guard ScreenCapture.hasPermission else { return nil }
        let windows = WindowInfo.allOnScreenWindows()
        let display = screen.displayID
        var ids = [CGWindowID]()
        if let wallpaper = WindowInfo.wallpaperWindow(in: windows, display: display) {
            ids.append(wallpaper.windowID)
        }
        if let menuBar = WindowInfo.menuBarWindow(in: windows, display: display) {
            ids.insert(menuBar.windowID, at: 0)
        }
        guard !ids.isEmpty else { return nil }
        let displayBounds = CGDisplayBounds(display)
        let strip = CGRect(x: displayBounds.minX, y: displayBounds.minY, width: displayBounds.width, height: 1)
        guard let image = ScreenCapture.legacyCapture(windows: ids, bounds: strip, option: .nominalResolution),
              let average = image.averageColor(ignoringAlpha: true)
        else {
            return nil
        }
        let color = NSColor(srgbRed: average.red, green: average.green, blue: average.blue, alpha: 1)
        let brightness = 0.299 * average.red + 0.587 * average.green + 0.114 * average.blue
        return Sample(color: color, isBright: brightness > 0.67)
    }
}
