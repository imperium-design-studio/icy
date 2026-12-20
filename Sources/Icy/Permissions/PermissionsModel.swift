//
//  PermissionsModel.swift
//  Icy
//

import AppKit
import Observation

/// Tracks Accessibility and Screen Recording access (PM-01, PM-02, PM-04).
///
/// macOS 27 no longer allows reading the TCC database, so state comes
/// only from `AXIsProcessTrusted` and `CGPreflightScreenCaptureAccess`.
@MainActor
@Observable
final class PermissionsModel {
    private(set) var hasAccessibility = AX.isTrusted
    private(set) var hasScreenRecording = ScreenCapture.hasPermission

    /// Called when a permission changes, in either direction.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var timer: Timer?

    /// Icy can run once Accessibility is granted.
    var canRun: Bool { hasAccessibility }
    /// Without Screen Recording, the Ice Bar, search images and layout
    /// editor are limited.
    var isLimitedMode: Bool { hasAccessibility && !hasScreenRecording }

    /// Polls for changes. Fast while onboarding is open, slower otherwise.
    func startMonitoring(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = interval / 4
        refresh()
    }

    func refresh() {
        let accessibility = AX.isTrusted
        let screenRecording = ScreenCapture.hasPermission
        guard accessibility != hasAccessibility || screenRecording != hasScreenRecording else { return }
        hasAccessibility = accessibility
        hasScreenRecording = screenRecording
        onChange?()
    }

    func requestAccessibility() {
        AX.requestTrust()
        openSettings(anchor: "Privacy_Accessibility")
    }

    func requestScreenRecording() {
        ScreenCapture.requestPermission()
        openSettings(anchor: "Privacy_ScreenCapture")
    }

    private func openSettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
