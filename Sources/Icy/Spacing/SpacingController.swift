//
//  SpacingController.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import os

/// Applies the menu bar item spacing offset (SP-01 to SP-04).
@MainActor
@Observable
final class SpacingController {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "Spacing")

    private(set) var isApplying = false
    /// Apps that didn't come back after the last apply.
    private(set) var failedApps = [String]()
    private(set) var lastResultMessage: String?

    init(app: AppModel) {
        self.app = app
    }

    /// The offset currently written to preferences.
    var appliedOffset: Int {
        let value = CFPreferencesCopyValue(
            SpacingOffset.spacingKey as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? Int
        return value.map { $0 - SpacingOffset.baseValue } ?? 0
    }

    /// Writes the offset and relaunches every app with a menu bar item.
    func apply(offset: Int) async {
        isApplying = true
        defer { isApplying = false }
        write(SpacingOffset.preferenceValue(for: offset))
        await relaunchMenuBarApps()
    }

    /// Removes the overrides (SP-03).
    func reset() async {
        app.settings.general.itemSpacingOffset = 0
        await apply(offset: 0)
        lastResultMessage = (lastResultMessage ?? "") + " Some system items may only return to the default spacing after you log out and back in."
    }

    /// SP-04: write through CFPreferences instead of spawning `defaults`.
    private func write(_ value: Int?) {
        let number = value.map { NSNumber(value: $0) }
        for key in [SpacingOffset.spacingKey, SpacingOffset.paddingKey] {
            CFPreferencesSetValue(
                key as CFString,
                number,
                kCFPreferencesAnyApplication,
                kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost
            )
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    /// SP-02: quits and reopens each app that owns a menu bar item.
    private func relaunchMenuBarApps() async {
        await app.items.refresh()
        let me = ProcessInfo.processInfo.processIdentifier
        var seen = Set<pid_t>()
        let apps = app.items.allItems.compactMap(\.sourceApplication).filter { running in
            let pid = running.processIdentifier
            guard pid != me, seen.insert(pid).inserted else { return false }
            guard let id = running.bundleIdentifier else { return false }
            return !SpacingOffset.selfRestartingApps.contains(id)
        }

        var failures = [String]()
        await withTaskGroup(of: String?.self) { group in
            for running in apps {
                let name = running.localizedName ?? running.bundleIdentifier ?? "Unknown app"
                let url = running.bundleURL
                let pid = running.processIdentifier
                group.addTask { @MainActor in
                    guard let url, let running = NSRunningApplication(processIdentifier: pid) else { return name }
                    return await Self.relaunch(running, url: url) ? nil : name
                }
            }
            for await failure in group {
                if let failure { failures.append(failure) }
            }
        }
        failedApps = failures.sorted()
        if failures.isEmpty {
            lastResultMessage = "Relaunched \(apps.count) app\(apps.count == 1 ? "" : "s")."
        } else {
            lastResultMessage = "These apps need to be restarted manually: \(failedApps.joined(separator: ", "))."
        }
        logger.info("Spacing applied; \(failures.count) app(s) failed to relaunch")
    }

    private static func relaunch(_ running: NSRunningApplication, url: URL) async -> Bool {
        guard running.terminate() else { return false }
        for _ in 0..<50 where !running.isTerminated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard running.isTerminated else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            return true
        } catch {
            return false
        }
    }
}
