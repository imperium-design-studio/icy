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

    /// Frames of the control items as AppKit reports them, in global
    /// top-left-origin coordinates. Used when status items have no
    /// windows (macOS 27).
    @ObservationIgnored var controlItemFrames: () -> [ControlItemRole: CGRect] = { [:] }

    /// Whether items were last read through Accessibility because the
    /// window server showed no status item windows.
    private(set) var usesAccessibilityDiscovery = false

    /// Refreshes are skipped while this returns `true` (during moves).
    @ObservationIgnored var isPaused: () -> Bool = { false }

    @ObservationIgnored private var knownWindowIDs = [CGWindowID]()
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var syntheticIDs = [String: CGWindowID]()
    @ObservationIgnored private var nextSyntheticID: CGWindowID = 0xF000_0000
    @ObservationIgnored private var pollTicks = 0
    @ObservationIgnored private var wroteDiagnostics = false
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
                self.pollTicks += 1
                // Without windows there's nothing cheap to compare, so in
                // Accessibility mode refresh every other second.
                if self.usesAccessibilityDiscovery {
                    if self.pollTicks % 2 == 0 { Task { await self.refresh() } }
                    return
                }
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
        if windows.isEmpty {
            await refreshFromAccessibility()
            return
        }
        usesAccessibilityDiscovery = false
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

    // MARK: Accessibility discovery (macOS 27)

    /// Reads items from each app's Accessibility extras menu bar. Icy's
    /// own items come from AppKit's frames for its status items.
    private func refreshFromAccessibility() async {
        let extras = await ItemSourceResolver.shared.extrasItems(includingOwnProcess: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let controlFrames = controlItemFrames()

        var controls = [ControlItemRole: MenuBarItem]()
        for (role, frame) in controlFrames {
            controls[role] = MenuBarItem(
                windowID: syntheticID(for: "icy|\(role.rawValue)"),
                tag: ItemTag(namespace: Constants.bundleIdentifier, title: role.autosaveName),
                ownerPID: ownPID,
                sourcePID: ownPID,
                bounds: frame,
                controlItem: role
            )
        }

        var others = [MenuBarItem]()
        var seenTags = Set<ItemTag>()
        for extra in extras where extra.pid != ownPID {
            let namespace = extra.bundleIdentifier ?? extra.appName ?? "pid-\(extra.pid)"
            let title = [extra.identifier, extra.title].compactMap { $0 }.first { !$0.isEmpty }
                ?? "Item-\(extra.index)"
            var tag = ItemTag(namespace: namespace, title: title)
            var suffix = 2
            let base = tag
            while seenTags.contains(tag) {
                tag = ItemTag(namespace: base.namespace, title: "\(base.title) (\(suffix))")
                suffix += 1
            }
            seenTags.insert(tag)
            others.append(MenuBarItem(
                windowID: syntheticID(for: "\(namespace)|\(tag.title)"),
                tag: tag,
                ownerPID: extra.pid,
                sourcePID: extra.pid,
                bounds: extra.frame,
                controlItem: nil
            ))
        }

        if !wroteDiagnostics {
            wroteDiagnostics = true
            Diagnostics.write(extras: extras, controlFrames: controlFrames)
        }

        usesAccessibilityDiscovery = true
        guard let hiddenDivider = controls[.hiddenDivider] else {
            loadError = "Icy couldn't find its own section divider in the menu bar.\n\nDetails: "
                + "\(extras.count) items found through Accessibility; \(controlFrames.count) of Icy's items have frames; "
                + "\(WindowServerDiagnostics.summary). A report was saved to \(Diagnostics.fileURL.path)."
            knownWindowIDs = []
            hasLoaded = true
            return
        }
        if others.isEmpty {
            loadError = "Icy couldn't read the menu bar's items.\n\nDetails: "
                + (AX.isTrusted ? "Accessibility returned no status items" : "Accessibility access isn't granted")
                + "; \(WindowServerDiagnostics.summary). A report was saved to \(Diagnostics.fileURL.path)."
            knownWindowIDs = []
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

        let previousTags = Set(allItems.map(\.tag))
        let isInitial = !hasLoaded
        let newTags = isInitial ? Set(others.map(\.tag)) : Set(others.map(\.tag)).subtracting(previousTags)
        let changed = newSections != sections || controls != controlItems

        knownWindowIDs = []
        sections = newSections
        controlItems = controls
        hasLoaded = true

        if changed || isInitial {
            onChange?(newTags, isInitial)
        }
    }

    /// A stable stand-in window ID for an item that has no window.
    private func syntheticID(for key: String) -> CGWindowID {
        if let id = syntheticIDs[key] { return id }
        let id = nextSyntheticID
        nextSyntheticID += 1
        syntheticIDs[key] = id
        return id
    }

    /// Writes the diagnostics report again, e.g. from Try Again.
    func writeDiagnostics() async {
        let extras = await ItemSourceResolver.shared.extrasItems(includingOwnProcess: true)
        Diagnostics.write(extras: extras, controlFrames: controlItemFrames())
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
