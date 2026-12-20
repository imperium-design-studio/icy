//
//  MenuBarItemStore.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import os

/// The current list of menu bar items, sorted into sections.
@MainActor
@Observable
final class MenuBarItemStore {
    /// Items per section, left to right. Control items are excluded.
    private(set) var sections: [SectionName: [MenuBarItem]] = [:]
    /// Icy's own status items as the window server reports them.
    private(set) var controlItems: [ControlItemRole: MenuBarItem] = [:]
    /// Whether at least one refresh has completed.
    private(set) var hasLoaded = false
    /// Why the last refresh couldn't sort items into sections, if it
    /// couldn't. Shown instead of a loading spinner.
    private(set) var loadError: String?

    /// Called after each refresh that changed something. The set holds the
    /// tags of items whose windows are new since the previous refresh
    /// (every item on the first refresh).
    @ObservationIgnored var onChange: ((_ newItems: Set<ItemTag>, _ isInitial: Bool) -> Void)?

    /// Maps window IDs to control item roles. Provided by the menu bar
    /// controller, which owns the status items.
    @ObservationIgnored var controlItemWindows: () -> [CGWindowID: ControlItemRole] = { [:] }

    /// Refreshes are skipped while this returns `true` (during moves).
    @ObservationIgnored var isPaused: () -> Bool = { false }

    @ObservationIgnored private var knownWindowIDs = [CGWindowID]()
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var needsRefreshAfterCurrent = false
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "ItemStore")

    // MARK: Access

    subscript(section: SectionName) -> [MenuBarItem] {
        sections[section, default: []]
    }

    /// Every managed item, left to right.
    var allItems: [MenuBarItem] {
        self[.alwaysHidden] + self[.hidden] + self[.visible]
    }

    var arrangement: Arrangement {
        Arrangement(sections: sections.mapValues { $0.map(\.tag) })
    }

    func item(for tag: ItemTag) -> MenuBarItem? {
        allItems.first { $0.tag == tag }
    }

    func section(of tag: ItemTag) -> SectionName? {
        SectionName.allCases.first { section in self[section].contains { $0.tag == tag } }
    }

    // MARK: Polling

    /// Starts a cheap once-a-second check of the window list. A full
    /// refresh only runs when windows appear or disappear.
    func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let current = Self.currentWindowIDs()
                if current != self.knownWindowIDs {
                    Task { await self.refresh() }
                }
            }
        }
        pollTimer?.tolerance = 0.3
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: Refresh

    /// Re-reads every status item window and recomputes sections.
    func refresh() async {
        guard !isPaused() else { return }
        if isRefreshing {
            needsRefreshAfterCurrent = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if needsRefreshAfterCurrent {
                needsRefreshAfterCurrent = false
                Task { await refresh() }
            }
        }

        let windowIDs = Self.currentWindowIDs()
        let windows = WindowInfo.windows(for: windowIDs)
        var controlWindows = controlItemWindows()
        // The window title of a status item is its autosave name, which
        // identifies Icy's own items even when frames don't line up.
        for window in windows where controlWindows[window.windowID] == nil {
            if let title = window.title, let role = ControlItemRole(rawValue: title) {
                controlWindows[window.windowID] = role
            }
        }
        logger.debug("Refresh: \(windowIDs.count) windows, \(controlWindows.count) control items")
        let foreign = windows.filter { controlWindows[$0.windowID] == nil }
        let sources = await ItemSourceResolver.shared.resolve(windows: foreign)

        var controls = [ControlItemRole: MenuBarItem]()
        var others = [MenuBarItem]()
        var seenTags = Set<ItemTag>()

        for window in windows {
            let bounds = WindowServer.shared.bounds(of: window.windowID) ?? window.bounds
            if let role = controlWindows[window.windowID] {
                controls[role] = MenuBarItem(
                    windowID: window.windowID,
                    tag: ItemTag(namespace: Constants.bundleIdentifier, title: role.autosaveName),
                    ownerPID: window.ownerPID,
                    sourcePID: ProcessInfo.processInfo.processIdentifier,
                    bounds: bounds,
                    controlItem: role
                )
                continue
            }
            let sourcePID = sources[window.windowID]
            var tag = Self.tag(for: window, sourcePID: sourcePID)
            // Two windows with the same tag would be indistinguishable in
            // the saved layout; number the duplicates.
            var suffix = 2
            let base = tag
            while seenTags.contains(tag) {
                tag = ItemTag(namespace: base.namespace, title: "\(base.title) (\(suffix))")
                suffix += 1
            }
            seenTags.insert(tag)
            others.append(MenuBarItem(
                windowID: window.windowID,
                tag: tag,
                ownerPID: window.ownerPID,
                sourcePID: sourcePID,
                bounds: bounds,
                controlItem: nil
            ))
        }

        guard let hiddenDivider = controls[.hiddenDivider] else {
            logger.error("Hidden divider not found among \(windows.count) status item windows")
            let details = "Details: \(windowIDs.count) window IDs, \(windows.count) described, "
                + "\(controlWindows.count) of Icy's items matched; \(WindowServerDiagnostics.summary)."
            loadError = (windows.isEmpty
                ? "Icy couldn't read the menu bar's items."
                : "Icy couldn't find its own section dividers among \(windows.count) menu bar items.")
                + "\n\n" + details
            knownWindowIDs = windowIDs
            hasLoaded = true
            return
        }
        loadError = nil
        let alwaysHiddenDivider = controls[.alwaysHiddenDivider]

        var newSections: [SectionName: [MenuBarItem]] = [.visible: [], .hidden: [], .alwaysHidden: []]
        for item in others.sorted(by: { $0.bounds.minX < $1.bounds.minX }) {
            let section: SectionName
            if item.bounds.minX >= hiddenDivider.bounds.maxX - 1 {
                section = .visible
            } else if let alwaysHiddenDivider, item.bounds.maxX <= alwaysHiddenDivider.bounds.minX + 1 {
                section = .alwaysHidden
            } else {
                section = .hidden
            }
            newSections[section, default: []].append(item)
        }

        let previousIDs = Set(knownWindowIDs)
        let isInitial = !hasLoaded
        let newTags = Set(others.filter { !previousIDs.contains($0.windowID) }.map(\.tag))
        let changed = newSections != sections || controls != controlItems

        knownWindowIDs = windowIDs
        sections = newSections
        controlItems = controls
        hasLoaded = true

        if changed || isInitial {
            onChange?(newTags, isInitial)
        }
    }

    /// Status item windows on the active space. If the space filter finds
    /// nothing (it relies on a private call whose behavior can change),
    /// falls back to every status item window.
    private static func currentWindowIDs() -> [CGWindowID] {
        let server = WindowServer.shared
        let onActiveSpace = server.statusItemWindowIDs(onScreenOnly: false, activeSpaceOnly: true)
        if !onActiveSpace.isEmpty { return onActiveSpace }
        return server.statusItemWindowIDs(onScreenOnly: false, activeSpaceOnly: false)
    }

    /// Builds the stable tag for a window.
    private static func tag(for window: WindowInfo, sourcePID: pid_t?) -> ItemTag {
        let title = window.title ?? ""
        if let sourcePID, let app = NSRunningApplication(processIdentifier: sourcePID) {
            let namespace = app.bundleIdentifier ?? app.localizedName ?? window.ownerName ?? "unknown"
            return ItemTag(namespace: namespace, title: title)
        }
        if let owner = window.owningApplication, owner.bundleIdentifier != ItemTag.controlCenterNamespace {
            return ItemTag(namespace: owner.bundleIdentifier ?? window.ownerName ?? "unknown", title: title)
        }
        return .ephemeral(windowID: window.windowID, title: title)
    }
}
