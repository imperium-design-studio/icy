//
//  HotkeyCenter.swift
//  Icy
//

import AppKit
import Carbon.HIToolbox
import IcyCore
import os

/// Registers global hotkeys with Carbon, still the only public API for
/// system-wide hotkeys (HK-01 to HK-05).
@MainActor
final class HotkeyCenter {
    unowned let app: AppModel
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "Hotkeys")
    private var registered = [UInt32: (ref: EventHotKeyRef, action: HotkeyAction)]()
    private var handlerRef: EventHandlerRef?
    private static let signature: OSType = 0x4963_7920 // "Icy "

    init(app: AppModel) {
        self.app = app
    }

    /// Installs the Carbon event handler once.
    func start() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, refcon in
            guard let event, let refcon else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(refcon).takeUnretainedValue()
            let id = hotKeyID.id
            MainActor.assumeIsolated { center.fire(id: id) }
            return noErr
        }, 1, &spec, refcon, &handlerRef)
        if status != noErr {
            logger.error("InstallEventHandler failed: \(status)")
        }
        reload()
    }

    /// Re-registers every binding from settings.
    func reload() {
        for (_, entry) in registered {
            UnregisterEventHotKey(entry.ref)
        }
        registered.removeAll()

        for (index, action) in HotkeyAction.allCases.enumerated() {
            guard let combination = app.settings.hotkeys.bindings[action] else { continue }
            // The always-hidden hotkey only works while that section exists.
            if action == .toggleAlwaysHiddenSection, !app.settings.advanced.enableAlwaysHiddenSection { continue }
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combination.keyCode,
                Self.carbonModifiers(combination.modifiers),
                EventHotKeyID(signature: Self.signature, id: id),
                GetEventDispatcherTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                registered[id] = (ref, action)
            } else {
                logger.error("Couldn't register \(combination.description) for \(action.rawValue): \(status)")
            }
        }
    }

    /// Temporarily releases every hotkey, so the recorder can capture a
    /// combination that is already bound.
    func suspend() {
        for (_, entry) in registered {
            UnregisterEventHotKey(entry.ref)
        }
        registered.removeAll()
    }

    private func fire(id: UInt32) {
        guard let action = registered[id]?.action else { return }
        switch action {
        case .toggleHiddenSection:
            app.menuBar.toggle(.hidden, trigger: .hotkey)
        case .toggleAlwaysHiddenSection:
            app.menuBar.toggle(.alwaysHidden, trigger: .hotkey)
        case .searchMenuBarItems:
            app.search.toggle()
        case .toggleIceBar:
            app.settings.general.useIceBar.toggle()
        case .toggleApplicationMenus:
            app.menuBar.toggleApplicationMenus()
        }
    }

    // MARK: Conversions

    static func carbonModifiers(_ modifiers: KeyModifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func modifiers(from flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }

    static func eventFlags(_ modifiers: KeyModifiers) -> NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        return result
    }

    /// Shows a hotkey next to a menu item. Only keys with a printable key
    /// equivalent can be shown.
    static func apply(_ combination: KeyCombination, to item: NSMenuItem) {
        let name = KeyCodes.displayName(for: combination.keyCode)
        let equivalent: String? = switch combination.keyCode {
        case KeyCodes.space: " "
        case KeyCodes.returnKey: "\r"
        case KeyCodes.tab: "\t"
        default: name.count == 1 ? name.lowercased() : nil
        }
        guard let equivalent else { return }
        item.keyEquivalent = equivalent
        item.keyEquivalentModifierMask = eventFlags(combination.modifiers)
    }

    /// Whether the user's system keyboard shortcuts already use the
    /// combination (Spotlight, Mission Control, screenshots and so on).
    static func isReservedBySystem(_ combination: KeyCombination) -> Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr,
              let hotKeys = unmanaged?.takeRetainedValue() as? [[String: Any]]
        else {
            return false
        }
        let modifiers = carbonModifiers(combination.modifiers)
        return hotKeys.contains { hotKey in
            guard (hotKey[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (hotKey[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let mods = (hotKey[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value
            else {
                return false
            }
            let relevant = UInt32(cmdKey | optionKey | controlKey | shiftKey)
            return code == combination.keyCode && (mods & relevant) == modifiers
        }
    }
}
