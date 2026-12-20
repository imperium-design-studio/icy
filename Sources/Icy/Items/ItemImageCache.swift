//
//  ItemImageCache.swift
//  Icy
//

import AppKit
import IcyCore
import Observation

/// Pictures of menu bar items for the Ice Bar, search and the layout
/// editor. Needs Screen Recording (PM-02).
@MainActor
@Observable
final class ItemImageCache {
    private(set) var images = [ItemTag: NSImage]()
    /// Whether the last capture failed for lack of permission.
    private(set) var isMissingPermission = false
    @ObservationIgnored private var isUpdating = false

    func image(for tag: ItemTag) -> NSImage? {
        images[tag]
    }

    /// Captures the given items. Existing images stay until replaced, so
    /// the UI doesn't flicker.
    func update(items: [MenuBarItem]) async {
        guard ScreenCapture.hasPermission else {
            isMissingPermission = true
            return
        }
        isMissingPermission = false
        guard !isUpdating, !items.isEmpty else { return }
        isUpdating = true
        defer { isUpdating = false }

        let scale = NSScreen.activeMenuBarScreen?.backingScaleFactor ?? 2
        let captured = await ScreenCapture.captureAll(windows: items.map(\.windowID), scale: scale)
        var updated = images
        for item in items {
            guard let cgImage = captured[item.windowID] else { continue }
            let size = CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
            updated[item.tag] = NSImage(cgImage: cgImage, size: size)
        }
        images = updated
    }

    /// Drops pictures of items that are no longer in the menu bar.
    func prune(keeping tags: Set<ItemTag>) {
        let pruned = images.filter { tags.contains($0.key) }
        if pruned.count != images.count {
            images = pruned
        }
    }
}
