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

    /// MenuBarAgent's Accessibility tree, three levels deep. On macOS 27
    /// its window has one child per drawn item, and the element inside
    /// each child belongs to the item's app.
    private static func menuBarAgentTree() -> [String] {
        var lines = ["MenuBarAgent Accessibility tree:"]
        let agents = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier?.localizedCaseInsensitiveContains("MenuBarAgent") == true
                || $0.localizedName == "MenuBarAgent"
        }
        guard let agent = agents.first else {
            lines.append("  MenuBarAgent isn't running (or isn't listed as an app)")
            return lines
        }
        lines.append("  \(agent.bundleIdentifier ?? "?") pid \(agent.processIdentifier)")
        let app = AX.application(pid: agent.processIdentifier)
        var budget = 400
        func describe(_ element: AXUIElement, depth: Int) {
            guard budget > 0 else { return }
            budget -= 1
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            let role = AX.attribute(element, kAXRoleAttribute, as: String.self) ?? "-"
            let subrole = AX.attribute(element, kAXSubroleAttribute, as: String.self) ?? "-"
            let frame = AX.frame(of: element).map { "\($0)" } ?? "-"
            let owner = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "pid \(pid)"
            let indent = String(repeating: "  ", count: depth + 1)
            lines.append(
                "\(indent)\(role)/\(subrole) owner \(owner) frame \(frame) title \(AX.title(of: element) ?? "-") "
                    + "id \(AX.identifier(of: element) ?? "-") desc \(AX.attribute(element, kAXDescriptionAttribute, as: String.self) ?? "-")"
            )
            guard depth < 4 else { return }
            for child in AX.children(of: element) { describe(child, depth: depth + 1) }
        }
        let windows = AX.attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) ?? []
        lines.append("  windows: \(windows.count)")
        for window in windows { describe(window, depth: 1) }
        if let extras = AX.extrasMenuBar(of: app) {
            lines.append("  extras menu bar:")
            describe(extras, depth: 1)
        }
        return lines
    }

    /// Whether Icy can see the file where macOS 27 keeps menu bar order.
    private static func layoutTableReport() -> [String] {
        var lines = ["Menu bar layout files:"]
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/com.apple.MenuBar")
        do {
            let names = try FileManager.default.subpathsOfDirectory(atPath: base.path)
            lines.append("  \(names.count) entries in \(base.path)")
            for name in names.prefix(60) {
                let url = base.appendingPathComponent(name)
                var isDirectory: ObjCBool = false
                FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                lines.append("    \(name)\(isDirectory.boolValue ? "/" : "")")
                guard !isDirectory.boolValue, name.hasSuffix(".plist") else { continue }
                if let data = try? Data(contentsOf: url),
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                    lines.append(contentsOf: describe(plist, indent: 6, depth: 0))
                } else {
                    lines.append("      (unreadable)")
                }
            }
        } catch {
            lines.append("  can't list \(base.path): \(error.localizedDescription)")
        }
        for domain in ["com.apple.MenuBarAgent", "com.apple.MenuBar", "com.apple.controlcenter"] {
            let keys = CFPreferencesCopyKeyList(
                domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
            ) as? [String] ?? []
            lines.append("  defaults \(domain): \(keys.count) keys")
            if !keys.isEmpty,
               let values = CFPreferencesCopyMultiple(
                   keys as CFArray, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
               ) as? [String: Any] {
                lines.append(contentsOf: describe(values, indent: 4, depth: 0))
            }
        }
        return lines
    }

    /// A property list's structure and short values, for working out the
    /// format of macOS 27's menu bar files.
    private static func describe(_ value: Any, indent: Int, depth: Int) -> [String] {
        let pad = String(repeating: " ", count: indent)
        guard depth < 5 else { return ["\(pad)…"] }
        switch value {
        case let dictionary as [String: Any]:
            return dictionary.keys.sorted().prefix(80).flatMap { key -> [String] in
                let child = dictionary[key]!
                if child is [String: Any] || child is [Any] {
                    return ["\(pad)\(key):"] + describe(child, indent: indent + 2, depth: depth + 1)
                }
                return ["\(pad)\(key): \(short(child))"]
            }
        case let array as [Any]:
            return array.prefix(80).enumerated().flatMap { index, child -> [String] in
                if child is [String: Any] || child is [Any] {
                    return ["\(pad)[\(index)]:"] + describe(child, indent: indent + 2, depth: depth + 1)
                }
                return ["\(pad)[\(index)] \(short(child))"]
            }
        default:
            return ["\(pad)\(short(value))"]
        }
    }

    private static func short(_ value: Any) -> String {
        if let data = value as? Data {
            if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                return "<data plist> \(String(describing: plist).prefix(300))"
            }
            return "<\(data.count) bytes>"
        }
        return "\(type(of: value)) \(String(describing: value).prefix(200))"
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
        lines.append("")
        lines.append(contentsOf: menuBarAgentTree())
        lines.append("")
        lines.append(contentsOf: layoutTableReport())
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
