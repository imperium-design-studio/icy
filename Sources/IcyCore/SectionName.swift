//
//  SectionName.swift
//  IcyCore
//

/// The three menu bar sections Icy manages, ordered from right to left
/// as they appear in the menu bar.
public enum SectionName: String, Codable, CaseIterable, Hashable, Sendable {
    /// Items right of the hidden divider. Always shown.
    case visible
    /// Items between the always-hidden divider and the hidden divider.
    case hidden
    /// Items left of the always-hidden divider. Only shown on demand.
    case alwaysHidden

    /// A name suitable for display in menus and settings.
    public var displayName: String {
        switch self {
        case .visible: "Visible"
        case .hidden: "Hidden"
        case .alwaysHidden: "Always-Hidden"
        }
    }
}
