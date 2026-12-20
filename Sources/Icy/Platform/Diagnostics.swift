//
//  Diagnostics.swift
//  Icy
//
//  A plain-text report of what Icy can see in the menu bar, written to
//  ~/Library/Logs/Icy/diagnostics.txt when item discovery falls back to
//  Accessibility or fails.
//

import AppKit

@MainActor
enum Diagnostics {
    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Icy/diagnostics.txt")
    }

    static func write(extras: [ItemSourceResolver.ExtrasItem], controlFrames: [ControlItemRole: CGRect]) {
        var lines = [String]()
        lines.append("Icy diagnostics, \(Date().formatted(.iso8601))")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Accessibility trusted: \(AX.isTrusted); screen capture: \(CGPreflightScreenCaptureAccess())")
        lines.append("Window list: \(WindowServerDiagnostics.summary)")
        lines.append("Status bar thickness: \(NSStatusBar.system.thickness)")
        lines.append("")
        lines.append("Screens (AppKit frames):")
        for screen in NSScreen.screens {
            lines.append("  \(screen.localizedName) frame \(screen.frame) visible \(screen.visibleFrame)")
        }
        lines.append("")
        lines.append("Icy's control items (AppKit frame, top-left origin):")
        for role in ControlItemRole.allCases {
            lines.append("  \(role.rawValue): \(controlFrames[role].map { "\($0)" } ?? "not in menu bar or no frame")")
        }
        lines.append("")
        lines.append("Accessibility extras items (\(extras.count)):")
        for item in extras.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            let app = item.bundleIdentifier ?? item.appName ?? "?"
            lines.append(
                "  \(app) [pid \(item.pid) #\(item.index)] frame \(item.frame) title \(item.title ?? "-") "
                    + "id \(item.identifier ?? "-") help \(item.help ?? "-") actions \(item.actions.joined(separator: ","))"
            )
        }
        let text = lines.joined(separator: "\n") + "\n"
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Icy: couldn't write diagnostics: \(error)")
        }
    }
}
