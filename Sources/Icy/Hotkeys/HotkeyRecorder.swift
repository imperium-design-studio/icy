//
//  HotkeyRecorder.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI

/// A field that records a key combination for one action and rejects
/// combinations macOS reserves.
struct HotkeyRecorder: View {
    let app: AppModel
    let action: HotkeyAction

    @State private var isRecording = false
    @State private var error: String?
    @State private var monitor: Any?

    private var combination: KeyCombination? {
        app.settings.hotkeys.bindings[action]
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
                Button {
                    isRecording ? stopRecording() : startRecording()
                } label: {
                    Text(label)
                        .frame(minWidth: 110)
                        .foregroundStyle(isRecording ? Color.accentColor : .primary)
                }
                .accessibilityLabel(isRecording ? "Recording hotkey for \(action.displayName)" : "Hotkey for \(action.displayName): \(combination?.description ?? "none")")

                if combination != nil, !isRecording {
                    Button {
                        app.settings.hotkeys.bindings[action] = nil
                        app.hotkeys.reload()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear hotkey")
                }
            }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onDisappear { stopRecording() }
    }

    private var label: String {
        if isRecording { return "Type a shortcut…" }
        return combination?.description ?? "Record Hotkey"
    }

    private func startRecording() {
        error = nil
        isRecording = true
        app.hotkeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if isRecording {
            isRecording = false
            app.hotkeys.reload()
        }
    }

    private func handle(_ event: NSEvent) {
        let keyCode = UInt32(event.keyCode)
        let modifiers = HotkeyCenter.modifiers(from: event.modifierFlags)
        if keyCode == KeyCodes.escape, modifiers.isEmpty {
            stopRecording()
            return
        }
        if keyCode == KeyCodes.delete, modifiers.isEmpty {
            app.settings.hotkeys.bindings[action] = nil
            stopRecording()
            return
        }
        let candidate = KeyCombination(keyCode: keyCode, modifiers: modifiers)
        if let failure = candidate.validate(against: app.settings.hotkeys.bindings, for: action) {
            error = failure.message
            return
        }
        if HotkeyCenter.isReservedBySystem(candidate) {
            error = KeyCombination.ValidationError.reservedBySystem.message
            return
        }
        error = nil
        app.settings.hotkeys.bindings[action] = candidate
        stopRecording()
    }
}
