//
//  Accessibility.swift
//  Icy
//

import AppKit
import ApplicationServices

/// Small, synchronous wrappers around the Accessibility C API.
///
/// Every element gets a short messaging timeout, so an unresponsive app
/// can block a call for at most that long.
enum AX {
    /// The default per-call timeout for elements Icy creates.
    static let messagingTimeout: Float = 0.25

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Asks macOS to show the Accessibility prompt.
    static func requestTrust() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func application(pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static var systemWide: AXUIElement {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value as? T
    }

    /// The bar that holds an app's status items ("extras").
    static func extrasMenuBar(of app: AXUIElement) -> AXUIElement? {
        guard let value: CFTypeRef = attribute(app, "AXExtrasMenuBar"),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (value as! AXUIElement) // swiftlint:disable:this force_cast
    }

    /// An app's main menu bar (the app menus).
    static func menuBar(of app: AXUIElement) -> AXUIElement? {
        guard let value: CFTypeRef = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (value as! AXUIElement) // swiftlint:disable:this force_cast
    }

    static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute, as: [AXUIElement].self) ?? []
    }

    static func isEnabled(_ element: AXUIElement) -> Bool {
        attribute(element, kAXEnabledAttribute, as: Bool.self) ?? false
    }

    static func title(of element: AXUIElement) -> String? {
        attribute(element, kAXTitleAttribute, as: String.self)
    }

    static func identifier(of element: AXUIElement) -> String? {
        attribute(element, kAXIdentifierAttribute, as: String.self)
    }

    /// An element's frame in global top-left-origin coordinates.
    static func frame(of element: AXUIElement) -> CGRect? {
        guard
            let positionValue: CFTypeRef = attribute(element, kAXPositionAttribute),
            let sizeValue: CFTypeRef = attribute(element, kAXSizeAttribute),
            CFGetTypeID(positionValue) == AXValueGetTypeID(),
            CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        else {
            return nil
        }
        // swiftlint:enable force_cast
        return CGRect(origin: position, size: size)
    }

    static func actions(of element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    @discardableResult
    static func perform(_ action: String, on element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    /// The frame covering the frontmost app's menus, in global
    /// top-left-origin coordinates.
    static func applicationMenuFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.menuBarOwningApplication ?? NSWorkspace.shared.frontmostApplication,
              let bar = menuBar(of: application(pid: app.processIdentifier))
        else {
            return nil
        }
        let frame = children(of: bar).reduce(CGRect.null) { result, child in
            guard isEnabled(child), let childFrame = frame(of: child) else { return result }
            return result.union(childFrame)
        }
        return frame.isNull || frame.width <= 0 ? nil : frame
    }
}
