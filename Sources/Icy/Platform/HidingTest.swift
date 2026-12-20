//
//  HidingTest.swift
//  Icy
//
//  An experiment for macOS 27, where MenuBarAgent draws every status item.
//  It sets the hidden divider to a series of lengths and records where
//  MenuBarAgent puts the divider and every other item, and whether its
//  overflow control appears. The results decide how Icy hides items there.
//

import AppKit
import Observation

@MainActor
enum HidingTest {
    private(set) static var isRunning = false

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Icy/hiding-test.txt")
    }

    static func run(app: AppModel) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let divider = app.menuBar.hiddenDivider
        let originalLength = divider.length
        var lines = ["Icy macOS 27 hiding test, \(Date().formatted(.iso8601))"]
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Original divider length: \(originalLength)")

        // Start from a small, visible divider so it sits on the bar.
        divider.length = 24
        try? await Task.sleep(for: .seconds(1.5))
        let baseline = await snapshot(app: app, label: "baseline, length 24")
        lines.append(contentsOf: baseline.lines)

        let free = max(baseline.freeSpace, 0)
        var lengths: [CGFloat] = [
            (free * 0.5).rounded(),
            max(free - 10, 30).rounded(),
            (free + 40).rounded(),
            (free + 400).rounded(),
            2_000,
            10_000,
        ]
        lengths = lengths.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }

        for length in lengths {
            divider.length = length
            try? await Task.sleep(for: .seconds(1.5))
            lines.append(contentsOf: await snapshot(app: app, label: "length \(length)").lines)
        }

        divider.length = originalLength
        try? await Task.sleep(for: .seconds(1))
        lines.append(contentsOf: await snapshot(app: app, label: "restored, length \(originalLength)").lines)

        let text = lines.joined(separator: "\n") + "\n"
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Icy: couldn't write hiding test: \(error)")
        }
    }

    private struct Snapshot {
        var lines: [String]
        var freeSpace: CGFloat
    }

    private static func snapshot(app: AppModel, label: String) async -> Snapshot {
        var lines = ["", "== \(label)"]
        let screenWidth = NSScreen.screens.first?.frame.width ?? 0
        let dividerFrame = app.menuBar.hiddenDivider.cgFrame
        let iconFrame = app.menuBar.icon.cgFrame
        lines.append("  divider (AppKit): \(dividerFrame.map { "\($0)" } ?? "-")")
        lines.append("  icon (AppKit): \(iconFrame.map { "\($0)" } ?? "-")")

        let menus = AX.applicationMenuFrame()
        lines.append("  app menus: \(menus.map { "\($0)" } ?? "-")")

        let extras = await ItemSourceResolver.shared.extrasItems(includingOwnProcess: true)
        let onBar = extras.filter { $0.frame.minY < 40 && $0.frame.maxX > 0 && $0.frame.minX < screenWidth }
        let offBar = extras.filter { !onBar.map(\.frame).contains($0.frame) }
        lines.append("  items on bar (\(onBar.count)):")
        for item in onBar.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            lines.append("    \(item.bundleIdentifier ?? "?") #\(item.index) \(item.frame) \(item.help ?? item.identifier ?? "")")
        }
        lines.append("  items off bar (\(offBar.count)):")
        for item in offBar {
            lines.append("    \(item.bundleIdentifier ?? "?") #\(item.index) \(item.frame) \(item.help ?? item.identifier ?? "")")
        }
        let overflow = overflowIndicators()
        lines.append("  overflow controls: \(overflow.isEmpty ? "none" : overflow.joined(separator: "; "))")

        let leftmostItem = onBar.map(\.frame.minX).min() ?? screenWidth
        let free = leftmostItem - (menus?.maxX ?? 0)
        lines.append("  free space between app menus and items: \(free)")
        return Snapshot(lines: lines, freeSpace: free)
    }

    /// Identifiers and frames of MenuBarAgent's overflow controls.
    private static func overflowIndicators() -> [String] {
        guard let agent = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.MenuBarAgent" || $0.localizedName == "MenuBarAgent"
        }) else {
            return ["MenuBarAgent not found"]
        }
        let app = AX.application(pid: agent.processIdentifier)
        var found = [String]()
        var budget = 600
        func walk(_ element: AXUIElement, depth: Int) {
            guard budget > 0, depth < 6 else { return }
            budget -= 1
            if let id = AX.identifier(of: element), id.hasPrefix("menu-bar-overflow") {
                found.append("\(id) \(AX.frame(of: element).map { "\($0)" } ?? "-")")
            }
            for child in AX.children(of: element) { walk(child, depth: depth + 1) }
        }
        for window in AX.attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) ?? [] {
            walk(window, depth: 0)
        }
        if let extras = AX.extrasMenuBar(of: app) { walk(extras, depth: 0) }
        return found
    }
}
