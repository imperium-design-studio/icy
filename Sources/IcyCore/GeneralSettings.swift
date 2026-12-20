//
//  GeneralSettings.swift
//  IcyCore
//

import Foundation

/// Where the Ice Bar appears.
public enum IceBarLocation: String, Codable, CaseIterable, Sendable {
    /// Decides based on what triggered the Ice Bar: under the pointer for
    /// mouse triggers, under the Icy icon otherwise.
    case dynamic
    /// Centered under the mouse pointer.
    case mousePointer
    /// Centered under the Icy icon.
    case iceIcon

    public var displayName: String {
        switch self {
        case .dynamic: "Dynamic"
        case .mousePointer: "Mouse pointer"
        case .iceIcon: "Icy icon"
        }
    }
}

/// When Icy hides sections again after showing them.
public enum RehideStrategy: String, Codable, CaseIterable, Sendable {
    /// Rehide on a click outside the menu bar, Ice Bar and Icy icon, or on
    /// a space change.
    case smart
    /// Rehide a fixed interval after the pointer leaves the menu bar.
    case timed
    /// Rehide when the frontmost app changes.
    case focusedApp

    public var displayName: String {
        switch self {
        case .smart: "Smart"
        case .timed: "Timed"
        case .focusedApp: "Focused app"
        }
    }
}

/// The built-in icon sets for the Icy icon.
public enum IconSet: String, Codable, CaseIterable, Sendable {
    case arrow, chevron, door, dot, ellipsis, iceCube, sunglasses, custom

    public var displayName: String {
        switch self {
        case .arrow: "Arrow"
        case .chevron: "Chevron"
        case .door: "Door"
        case .dot: "Dot"
        case .ellipsis: "Ellipsis"
        case .iceCube: "Ice Cube"
        case .sunglasses: "Sunglasses"
        case .custom: "Custom"
        }
    }

    /// The built-in sets, excluding ``custom``.
    public static var builtIn: [IconSet] {
        allCases.filter { $0 != .custom }
    }
}

/// Settings shown in the General pane.
public struct GeneralSettings: Codable, Equatable, Sendable {
    public var showIcyIcon = true
    public var iconSet = IconSet.dot
    /// Bookmark data for the last chosen custom icon image.
    public var customIconBookmark: Data?
    public var customIconIsTemplate = false

    public var useIceBar = false
    public var iceBarLocation = IceBarLocation.dynamic

    public var showOnClick = true
    public var showOnHover = false
    public var showOnScroll = true

    public var autoRehide = true
    public var rehideStrategy = RehideStrategy.smart
    /// Seconds before rehiding with the timed strategy (0 to 30).
    public var rehideInterval: Double = 15

    /// Offset added to the system's status item spacing (-16 to 16).
    public var itemSpacingOffset: Int = 0

    public init() {}

    public static let rehideIntervalRange: ClosedRange<Double> = 0...30

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GeneralSettings()
        showIcyIcon = try c.decodeIfPresent(Bool.self, forKey: .showIcyIcon) ?? d.showIcyIcon
        iconSet = (try? c.decodeIfPresent(IconSet.self, forKey: .iconSet)) ?? d.iconSet
        customIconBookmark = try c.decodeIfPresent(Data.self, forKey: .customIconBookmark)
        customIconIsTemplate = try c.decodeIfPresent(Bool.self, forKey: .customIconIsTemplate) ?? d.customIconIsTemplate
        useIceBar = try c.decodeIfPresent(Bool.self, forKey: .useIceBar) ?? d.useIceBar
        iceBarLocation = (try? c.decodeIfPresent(IceBarLocation.self, forKey: .iceBarLocation)) ?? d.iceBarLocation
        showOnClick = try c.decodeIfPresent(Bool.self, forKey: .showOnClick) ?? d.showOnClick
        showOnHover = try c.decodeIfPresent(Bool.self, forKey: .showOnHover) ?? d.showOnHover
        showOnScroll = try c.decodeIfPresent(Bool.self, forKey: .showOnScroll) ?? d.showOnScroll
        autoRehide = try c.decodeIfPresent(Bool.self, forKey: .autoRehide) ?? d.autoRehide
        rehideStrategy = (try? c.decodeIfPresent(RehideStrategy.self, forKey: .rehideStrategy)) ?? d.rehideStrategy
        rehideInterval = (try c.decodeIfPresent(Double.self, forKey: .rehideInterval) ?? d.rehideInterval)
            .clamped(to: Self.rehideIntervalRange)
        itemSpacingOffset = SpacingOffset.clamp(try c.decodeIfPresent(Int.self, forKey: .itemSpacingOffset) ?? 0)
    }
}

/// The style of the section dividers.
public enum SectionDividerStyle: String, Codable, CaseIterable, Sendable {
    case none
    case chevron

    public var displayName: String {
        switch self {
        case .none: "None"
        case .chevron: "Chevron"
        }
    }
}

/// Settings shown in the Advanced pane.
public struct AdvancedSettings: Codable, Equatable, Sendable {
    public var enableAlwaysHiddenSection = false
    public var showAllSectionsOnCommandDrag = true
    public var sectionDividerStyle = SectionDividerStyle.none
    public var hideApplicationMenus = true
    public var enableSecondaryContextMenu = true
    /// Seconds to wait before showing on hover (0 to 1, 0.1 steps).
    public var showOnHoverDelay: Double = 0.2
    /// Seconds a temporarily shown item stays before moving back (0 to 60).
    public var temporaryShowInterval: Double = 15

    public init() {}

    public static let showOnHoverDelayRange: ClosedRange<Double> = 0...1
    public static let temporaryShowIntervalRange: ClosedRange<Double> = 0...60

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AdvancedSettings()
        enableAlwaysHiddenSection = try c.decodeIfPresent(Bool.self, forKey: .enableAlwaysHiddenSection) ?? d.enableAlwaysHiddenSection
        showAllSectionsOnCommandDrag = try c.decodeIfPresent(Bool.self, forKey: .showAllSectionsOnCommandDrag) ?? d.showAllSectionsOnCommandDrag
        sectionDividerStyle = (try? c.decodeIfPresent(SectionDividerStyle.self, forKey: .sectionDividerStyle)) ?? d.sectionDividerStyle
        hideApplicationMenus = try c.decodeIfPresent(Bool.self, forKey: .hideApplicationMenus) ?? d.hideApplicationMenus
        enableSecondaryContextMenu = try c.decodeIfPresent(Bool.self, forKey: .enableSecondaryContextMenu) ?? d.enableSecondaryContextMenu
        showOnHoverDelay = (try c.decodeIfPresent(Double.self, forKey: .showOnHoverDelay) ?? d.showOnHoverDelay)
            .clamped(to: Self.showOnHoverDelayRange)
        temporaryShowInterval = (try c.decodeIfPresent(Double.self, forKey: .temporaryShowInterval) ?? d.temporaryShowInterval)
            .clamped(to: Self.temporaryShowIntervalRange)
    }
}

extension Comparable {
    /// Returns the value limited to the given range.
    public func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
