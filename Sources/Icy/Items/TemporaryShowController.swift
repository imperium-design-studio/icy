//
//  TemporaryShowController.swift
//  Icy
//

import AppKit
import IcyCore
import os

/// Temporarily moves a hidden item into the visible section so its menu
/// can open, then moves it back (MB-13, RH-05).
@MainActor
final class TemporaryShowController {
    unowned let app: AppModel
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "TemporaryShow")

    private struct Entry {
        let tag: ItemTag
        /// Where to put the item back.
        let returnMove: PlannedMove
    }

    private var entries = [Entry]()
    private var rehideTask: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
    }

    /// Whether the item is currently shown temporarily.
    func isTemporarilyShown(_ tag: ItemTag) -> Bool {
        entries.contains { $0.tag == tag }
    }

    /// The tags currently away from their real place.
    var temporarilyShownTags: Set<ItemTag> { Set(entries.map(\.tag)) }

    /// Shows the item and forwards a click to it.
    func show(_ item: MenuBarItem, clickWith button: CGMouseButton) async {
        app.iceBar.close()
        app.search.close()

        guard let section = app.items.section(of: item.tag) else { return }
        if section == .visible {
            await click(item, button: button)
            return
        }
        guard let hiddenDivider = app.items.controlItems[.hiddenDivider] else { return }

        // Remember the item's current neighbor to return it there later.
        let arrangement = app.items.arrangement
        let index = arrangement[section].firstIndex(of: item.tag) ?? 0
        let returnMove = LayoutPlanner.move(item.tag, toSection: section, index: index, in: arrangement)

        do {
            try await app.mover.move(item, to: .rightOf(hiddenDivider))
        } catch {
            logger.error("Couldn't show \(item.tag): \(error.localizedDescription)")
            return
        }
        if !isTemporarilyShown(item.tag) {
            entries.append(Entry(tag: item.tag, returnMove: returnMove))
        }
        await app.items.refresh()
        // Give the item a moment to settle in its new place.
        try? await Task.sleep(for: .milliseconds(50))
        if let moved = app.items.item(for: item.tag) {
            await click(moved, button: button)
        }
        scheduleRehide()
    }

    private func click(_ item: MenuBarItem, button: CGMouseButton) async {
        do {
            try await app.mover.click(item, button: button)
        } catch {
            logger.error("Couldn't click \(item.tag): \(error.localizedDescription)")
        }
    }

    private func scheduleRehide() {
        rehideTask?.cancel()
        let interval = app.settings.advanced.temporaryShowInterval
        rehideTask = Task {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            // Wait while a menu is open, so the item doesn't move out from
            // under its own menu.
            while Self.isMenuOpen() {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            await returnAll()
        }
    }

    /// Moves every temporarily shown item back where it came from.
    func returnAll() async {
        let pending = entries
        entries.removeAll()
        await app.items.refresh()
        for entry in pending {
            guard let item = app.items.item(for: entry.tag),
                  let destination = app.layoutKeeper.resolve(entry.returnMove.target)
            else {
                continue
            }
            do {
                try await app.mover.move(item, to: destination)
            } catch {
                logger.error("Couldn't return \(entry.tag): \(error.localizedDescription)")
            }
        }
        await app.items.refresh()
    }

    /// Whether a pop-up menu window is on screen.
    private static func isMenuOpen() -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return WindowInfo.onScreenWindows().contains { $0.layer == level }
    }
}
