//
//  ItemSourceResolver.swift
//  Icy
//

import AppKit
import IcyCore
import os

/// Works out which app each status item window belongs to.
///
/// Through macOS 25 the window's owner was the app itself. From macOS 26
/// every status item window is owned by Control Center, so the owner is
/// found by matching the window's frame against the frames of each app's
/// Accessibility "extras" menu bar children. Ice does this in an XPC
/// helper; Icy does it on this actor with short AX messaging timeouts,
/// which bounds how long an unresponsive app can stall a lookup.
actor ItemSourceResolver {
    static let shared = ItemSourceResolver()

    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "ItemSourceResolver")
    private var cache = [CGWindowID: pid_t]()
    /// Apps known to have no extras menu bar, skipped until they relaunch.
    private var appsWithoutExtras = Set<pid_t>()

    /// Returns the source PID for each window. Windows whose source
    /// can't be determined are left out.
    func resolve(windows: [WindowInfo]) -> [CGWindowID: pid_t] {
        let live = Set(windows.map(\.windowID))
        cache = cache.filter { live.contains($0.key) }

        var result = [CGWindowID: pid_t]()
        var unresolved = [WindowInfo]()
        for window in windows {
            if let pid = cache[window.windowID] {
                result[window.windowID] = pid
            } else if !Self.isHostedByControlCenter(window) {
                // Older behavior: the owner is the app itself.
                result[window.windowID] = window.ownerPID
                cache[window.windowID] = window.ownerPID
            } else {
                unresolved.append(window)
            }
        }
        guard !unresolved.isEmpty, AX.isTrusted else {
            return result
        }

        // Build a frame index from every app's extras menu bar once.
        var frames = [(center: CGPoint, pid: pid_t)]()
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.isFinishedLaunching && !app.isTerminated && !appsWithoutExtras.contains(app.processIdentifier)
        }
        for app in apps {
            let pid = app.processIdentifier
            guard let bar = AX.extrasMenuBar(of: AX.application(pid: pid)) else {
                // Regular apps rarely gain an extras bar later; accessory
                // and background apps might, so only skip regular apps.
                if app.activationPolicy == .regular {
                    appsWithoutExtras.insert(pid)
                }
                continue
            }
            for child in AX.children(of: bar) {
                if let frame = AX.frame(of: child) {
                    frames.append((CGPoint(x: frame.midX, y: frame.midY), pid))
                }
            }
        }

        for window in unresolved {
            let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
            let match = frames.first { candidate in
                abs(candidate.center.x - center.x) <= 1 && abs(candidate.center.y - center.y) <= 1
            }
            if let match {
                result[window.windowID] = match.pid
                cache[window.windowID] = match.pid
            } else {
                logger.debug("No source found for window \(window.windowID)")
            }
        }
        return result
    }

    /// A status item as Accessibility reports it.
    struct ExtrasItem: Sendable {
        let pid: pid_t
        let bundleIdentifier: String?
        let appName: String?
        let index: Int
        let frame: CGRect
        let title: String?
        let identifier: String?
        let help: String?
        let actions: [String]
    }

    /// Every app's status items from its Accessibility extras menu bar.
    ///
    /// On macOS 27 status items no longer have windows of their own
    /// (MenuBarAgent draws them all), so this is the only per-item source.
    func extrasItems(includingOwnProcess: Bool) -> [ExtrasItem] {
        guard AX.isTrusted else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var result = [ExtrasItem]()
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.isFinishedLaunching && !app.isTerminated
                && !(app.activationPolicy == .regular && appsWithoutExtras.contains(app.processIdentifier))
                && (includingOwnProcess || app.processIdentifier != ownPID)
        }
        for app in apps {
            let pid = app.processIdentifier
            guard let bar = AX.extrasMenuBar(of: AX.application(pid: pid)) else {
                if app.activationPolicy == .regular {
                    appsWithoutExtras.insert(pid)
                }
                continue
            }
            for (index, child) in AX.children(of: bar).enumerated() {
                guard let frame = AX.frame(of: child) else { continue }
                result.append(ExtrasItem(
                    pid: pid,
                    bundleIdentifier: app.bundleIdentifier,
                    appName: app.localizedName,
                    index: index,
                    frame: frame,
                    title: AX.title(of: child),
                    identifier: AX.identifier(of: child),
                    help: AX.attribute(child, kAXHelpAttribute, as: String.self)
                        ?? AX.attribute(child, kAXDescriptionAttribute, as: String.self),
                    actions: AX.actions(of: child)
                ))
            }
        }
        return result
    }

    /// Forgets apps that quit so a relaunched app is checked again.
    func applicationsChanged(running: Set<pid_t>) {
        appsWithoutExtras.formIntersection(running)
        cache = cache.filter { running.contains($0.value) }
    }

    /// Performs an Accessibility action on an item's element, the
    /// preferred way to open its menu (AXPress for a left click,
    /// AXShowMenu for a right click). Returns `false` when the element
    /// can't be found or doesn't support the action.
    func perform(_ action: String, on item: MenuBarItem) -> Bool {
        guard AX.isTrusted,
              let pid = item.sourcePID,
              let bar = AX.extrasMenuBar(of: AX.application(pid: pid))
        else {
            return false
        }
        let bounds = item.currentBounds ?? item.bounds
        let element = AX.children(of: bar).first { child in
            guard let frame = AX.frame(of: child) else { return false }
            return abs(frame.midX - bounds.midX) <= 1 && abs(frame.midY - bounds.midY) <= 1
        }
        guard let element, AX.actions(of: element).contains(action) else {
            return false
        }
        return AX.perform(action, on: element)
    }

    /// Every status item window is hosted by Control Center from macOS 26.
    /// Unresolved Control Center windows get a session-only tag.
    private static func isHostedByControlCenter(_ window: WindowInfo) -> Bool {
        window.owningApplication?.bundleIdentifier == ItemTag.controlCenterNamespace
    }
}
