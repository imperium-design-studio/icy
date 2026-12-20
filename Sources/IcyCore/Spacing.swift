//
//  Spacing.swift
//  IcyCore
//

/// The menu bar item spacing offset (SP-01).
///
/// macOS reads two keys from the current host's global domain:
/// `NSStatusItemSpacing` and `NSStatusItemSelectionPadding`. Both default
/// to 16. Icy stores an offset and writes `16 + offset` to both.
public enum SpacingOffset {
    public static let range: ClosedRange<Int> = -16...16
    public static let step = 2
    public static let baseValue = 16

    public static let spacingKey = "NSStatusItemSpacing"
    public static let paddingKey = "NSStatusItemSelectionPadding"

    /// Clamps to the range and rounds to the nearest step.
    public static func clamp(_ offset: Int) -> Int {
        let clamped = offset.clamped(to: range)
        let rounded = Int((Double(clamped) / Double(step)).rounded()) * step
        return rounded.clamped(to: range)
    }

    /// The value to write for both keys, or `nil` to delete the overrides.
    public static func preferenceValue(for offset: Int) -> Int? {
        let offset = clamp(offset)
        return offset == 0 ? nil : baseValue + offset
    }

    /// Bundle identifiers that relaunch themselves after a spacing change,
    /// so Icy must not quit them (SP-02).
    public static let selfRestartingApps: Set<String> = [
        "com.apple.controlcenter",
        "com.apple.Spotlight",
        "com.apple.systemuiserver",
    ]
}
