//
//  LayoutKeeper.swift
//  Icy
//

import AppKit
import IcyCore
import os

/// Remembers each item's section and order, and puts items back when
/// macOS re-adds them at the far left (MB-14). Also keeps Icy's own
/// control items in order (MB-15).
@MainActor
final class LayoutKeeper {
    unowned let app: AppModel
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "LayoutKeeper")
    private var isApplying = false
    private var pendingRestore = Set<ItemTag>()
    private var restoreTask: Task<Void, Never>?


    init(app: AppModel) {
        self.app = app
    }

    /// Called by the item store after every refresh that changed things.
    func itemsChanged(newItems: Set<ItemTag>, isInitial: Bool) {
        guard !isApplying, !app.mover.isBusy else { return }
        Task { await enforceControlItemOrder() }

        let saved = app.settings.layout
        if saved.isEmpty {
            // First run: remember whatever the menu bar looks like now.
            save()
            return
        }

        let restorable = (isInitial ? Set(app.items.allItems.map(\.tag)) : newItems)
            .subtracting(app.temporaryShow.temporarilyShownTags)
            .filter { saved.contains($0) }
        if restorable.isEmpty {
            // Nothing to restore; new apps are recorded where they landed.
            if !newItems.isEmpty { save() }
            return
        }
        pendingRestore.formUnion(restorable)
        // Apps often add several items in quick succession; batch them.
        restoreTask?.cancel()
        restoreTask = Task {
            try? await Task.sleep(for: .milliseconds(isInitial ? 1500 : 600))
            guard !Task.isCancelled else { return }
            await restorePending()
        }
    }

    /// Called after the user Command-drags items or arranges them in the
    /// layout editor: the current arrangement becomes the saved one.
    func userRearranged() {
        guard !isApplying else { return }
        save()
    }

    private func save() {
        var arrangement = app.items.arrangement
        // Temporarily shown items are saved where they belong.
        for tag in app.temporaryShow.temporarilyShownTags {
            for section in SectionName.allCases {
                arrangement[section].removeAll { $0 == tag }
            }
        }
        let merged = app.settings.layout.merging(arrangement)
        if merged != app.settings.layout {
            app.settings.layout = merged
        }
    }

    private func restorePending() async {
        let restoring = pendingRestore
        pendingRestore.removeAll()
        guard AX.isTrusted, !restoring.isEmpty else { return }

        isApplying = true
        defer { isApplying = false }

        await app.items.refresh()
        let alwaysHiddenEnabled = app.menuBar.isEnabled(.alwaysHidden)
        let current = app.items.arrangement
        let target = LayoutPlanner.targetArrangement(
            current: current,
            saved: app.settings.layout,
            restoring: restoring,
            alwaysHiddenEnabled: alwaysHiddenEnabled
        )
        let moves = LayoutPlanner.moves(from: current, to: target, alwaysHiddenEnabled: alwaysHiddenEnabled)
        guard !moves.isEmpty else { return }
        logger.info("Restoring \(moves.count) item(s) to their saved places")
        await apply(moves)
        save()
    }

    /// Runs planned moves against the real menu bar.
    func apply(_ moves: [PlannedMove]) async {
        for move in moves {
            await app.items.refresh()
            guard let item = app.items.item(for: move.item),
                  let destination = resolve(move.target)
            else {
                continue
            }
            do {
                try await app.mover.move(item, to: destination)
            } catch {
                logger.error("Move of \(move.item) failed: \(error.localizedDescription)")
            }
        }
        await app.items.refresh()
    }

    /// Converts a planned target into a concrete destination item.
    func resolve(_ target: MoveTarget) -> MenuBarItemMover.Destination? {
        func item(for anchor: MoveAnchor) -> MenuBarItem? {
            switch anchor {
            case .item(let tag): app.items.item(for: tag)
            case .divider(.hidden): app.items.controlItems[.hiddenDivider]
            case .divider(.alwaysHidden): app.items.controlItems[.alwaysHiddenDivider]
            case .divider(.visible): app.items.controlItems[.hiddenDivider]
            }
        }
        switch target {
        case .leftOf(let anchor): return item(for: anchor).map { .leftOf($0) }
        case .rightOf(let anchor): return item(for: anchor).map { .rightOf($0) }
        }
    }

    /// Moves a single item for the layout editor or the Ice Bar, then
    /// records the result as the saved layout.
    func userMove(_ move: PlannedMove) async throws {
        await app.items.refresh()
        guard let item = app.items.item(for: move.item),
              let destination = resolve(move.target)
        else {
            throw MenuBarItemMover.MoveError.itemNotFound
        }
        isApplying = true
        defer { isApplying = false }
        try await app.mover.move(item, to: destination)
        await app.items.refresh()
        save()
    }

    // MARK: Control item order (MB-15)

    /// Keeps the order always-hidden divider, hidden divider, Icy icon,
    /// left to right, repairing it if the user dragged one out of place.
    private func enforceControlItemOrder() async {
        let controls = app.items.controlItems
        guard let hidden = controls[.hiddenDivider] else { return }
        if let icon = controls[.icon], app.settings.general.showIcyIcon, icon.bounds.minX < hidden.bounds.minX {
            logger.info("Hidden divider is right of the Icy icon; repairing")
            try? await app.mover.move(hidden, to: .leftOf(icon))
            await app.items.refresh()
        }
        if let always = app.items.controlItems[.alwaysHiddenDivider],
           let hidden = app.items.controlItems[.hiddenDivider],
           app.menuBar.isEnabled(.alwaysHidden),
           always.bounds.minX > hidden.bounds.minX {
            logger.info("Always-hidden divider is right of the hidden divider; repairing")
            try? await app.mover.move(always, to: .leftOf(hidden))
            await app.items.refresh()
        }
    }
}
