//
//  Appearance.swift
//  IcyCore
//

import Foundation

/// An sRGB color with alpha, stored as components so it can be encoded
/// and compared without AppKit.
public struct RGBAColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red.clamped(to: 0...1)
        self.green = green.clamped(to: 0...1)
        self.blue = blue.clamped(to: 0...1)
        self.alpha = alpha.clamped(to: 0...1)
    }

    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
    public static let white = RGBAColor(red: 1, green: 1, blue: 1)
    public static let clear = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)

    /// Perceived brightness from 0 (black) to 1 (white).
    public var brightness: Double {
        0.299 * red + 0.587 * green + 0.114 * blue
    }

    /// Linear interpolation between two colors.
    public static func mix(_ a: RGBAColor, _ b: RGBAColor, fraction t: Double) -> RGBAColor {
        let t = t.clamped(to: 0...1)
        return RGBAColor(
            red: a.red + (b.red - a.red) * t,
            green: a.green + (b.green - a.green) * t,
            blue: a.blue + (b.blue - a.blue) * t,
            alpha: a.alpha + (b.alpha - a.alpha) * t
        )
    }
}

/// One color stop in a gradient.
public struct GradientStop: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var color: RGBAColor
    /// Position from 0 (leading edge) to 1 (trailing edge).
    public var location: Double

    public init(id: UUID = UUID(), color: RGBAColor, location: Double) {
        self.id = id
        self.color = color
        self.location = location.clamped(to: 0...1)
    }
}

/// A horizontal multi-stop gradient.
public struct TintGradient: Codable, Hashable, Sendable {
    public var stops: [GradientStop]

    public init(stops: [GradientStop]) {
        self.stops = stops
    }

    /// The stops sorted by location.
    public var sortedStops: [GradientStop] {
        stops.sorted { $0.location < $1.location }
    }

    /// The default two-stop gradient.
    public static let defaultGradient = TintGradient(stops: [
        GradientStop(color: RGBAColor(red: 1, green: 0, blue: 0), location: 0),
        GradientStop(color: RGBAColor(red: 0, green: 0, blue: 1), location: 1),
    ])

    /// The interpolated color at a location, used when adding a stop.
    public func color(at location: Double) -> RGBAColor {
        let stops = sortedStops
        guard let first = stops.first, let last = stops.last else {
            return .clear
        }
        if location <= first.location { return first.color }
        if location >= last.location { return last.color }
        for (lhs, rhs) in zip(stops, stops.dropFirst()) where location >= lhs.location && location <= rhs.location {
            let span = rhs.location - lhs.location
            let fraction = span == 0 ? 0 : (location - lhs.location) / span
            return .mix(lhs.color, rhs.color, fraction: fraction)
        }
        return last.color
    }

    /// Adds a stop at the given location with the interpolated color.
    public mutating func insertStop(at location: Double) -> GradientStop {
        let stop = GradientStop(color: color(at: location), location: location)
        stops.append(stop)
        return stop
    }

    /// Removes a stop, keeping at least two.
    @discardableResult
    public mutating func removeStop(id: UUID) -> Bool {
        guard stops.count > 2 else { return false }
        stops.removeAll { $0.id == id }
        return true
    }
}

/// How the menu bar or shape is tinted.
public enum TintKind: String, Codable, CaseIterable, Sendable {
    case none, solid, gradient

    public var displayName: String {
        switch self {
        case .none: "None"
        case .solid: "Solid"
        case .gradient: "Gradient"
        }
    }
}

/// Settings that can differ between light and dark mode.
public struct AppearanceStyle: Codable, Hashable, Sendable {
    public var tintKind = TintKind.none
    public var tintColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.2)
    public var tintGradient = TintGradient.defaultGradient
    public var hasShadow = false
    public var hasBorder = false
    public var borderColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.6)
    public var borderWidth: Double = 1

    public init() {}

    public static let borderWidthRange: ClosedRange<Double> = 1...3
}

/// The shape of an end cap.
public enum EndCap: String, Codable, CaseIterable, Sendable {
    case square, round
}

/// The overall shape drawn over the menu bar.
public enum ShapeKind: String, Codable, CaseIterable, Sendable {
    /// No shape: tint, border and shadow cover the whole menu bar.
    case none
    /// One rounded bar from the app menus to the last item.
    case full
    /// Two islands, one for the app menus and one for the items.
    case split

    public var displayName: String {
        switch self {
        case .none: "None"
        case .full: "Full"
        case .split: "Split"
        }
    }
}

/// End caps for a single bar.
public struct EndCaps: Codable, Hashable, Sendable {
    public var leading = EndCap.round
    public var trailing = EndCap.round
    public init(leading: EndCap = .round, trailing: EndCap = .round) {
        self.leading = leading
        self.trailing = trailing
    }
}

/// The complete menu bar appearance, version 2.
///
/// Version 2 added separate light and dark styles.
public struct AppearanceConfiguration: Codable, Hashable, Sendable {
    public var useDynamicAppearance = false
    /// The style used when ``useDynamicAppearance`` is off.
    public var staticStyle = AppearanceStyle()
    public var lightStyle = AppearanceStyle()
    public var darkStyle = AppearanceStyle()

    public var shapeKind = ShapeKind.none
    public var fullShape = EndCaps()
    public var splitLeading = EndCaps()
    public var splitTrailing = EndCaps()
    /// Insets the shape away from the screen edges on notched displays.
    public var isInset = true

    public init() {}

    public static let defaults = AppearanceConfiguration()

    /// The style to draw for the given system appearance.
    public func style(isDark: Bool) -> AppearanceStyle {
        guard useDynamicAppearance else { return staticStyle }
        return isDark ? darkStyle : lightStyle
    }

    /// Whether anything at all needs to be drawn.
    public var drawsAnything: Bool {
        let styles = useDynamicAppearance ? [lightStyle, darkStyle] : [staticStyle]
        return shapeKind != .none || styles.contains { $0.tintKind != .none || $0.hasBorder || $0.hasShadow }
    }
}

/// The version 1 appearance layout, with a single style and no light or
/// dark variants. Kept to migrate older settings documents.
public struct AppearanceConfigurationV1: Codable, Hashable, Sendable {
    public var tintKind = TintKind.none
    public var tintColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.2)
    public var tintGradient = TintGradient.defaultGradient
    public var hasShadow = false
    public var hasBorder = false
    public var borderColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.6)
    public var borderWidth: Double = 1
    public var shapeKind = ShapeKind.none
    public var fullShape = EndCaps()
    public var splitLeading = EndCaps()
    public var splitTrailing = EndCaps()
    public var isInset = true

    public init() {}

    /// Converts to version 2. The single style becomes the static style
    /// and seeds both the light and dark styles.
    public func migrated() -> AppearanceConfiguration {
        var style = AppearanceStyle()
        style.tintKind = tintKind
        style.tintColor = tintColor
        style.tintGradient = tintGradient
        style.hasShadow = hasShadow
        style.hasBorder = hasBorder
        style.borderColor = borderColor
        style.borderWidth = borderWidth

        var result = AppearanceConfiguration()
        result.useDynamicAppearance = false
        result.staticStyle = style
        result.lightStyle = style
        result.darkStyle = style
        result.shapeKind = shapeKind
        result.fullShape = fullShape
        result.splitLeading = splitLeading
        result.splitTrailing = splitTrailing
        result.isInset = isInset
        return result
    }
}

// MARK: - Lenient decoding

// Missing keys fall back to defaults so adding a setting never discards
// a user's existing appearance.

extension AppearanceStyle {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppearanceStyle()
        tintKind = (try? c.decodeIfPresent(TintKind.self, forKey: .tintKind)) ?? d.tintKind
        tintColor = (try? c.decodeIfPresent(RGBAColor.self, forKey: .tintColor)) ?? d.tintColor
        tintGradient = (try? c.decodeIfPresent(TintGradient.self, forKey: .tintGradient)) ?? d.tintGradient
        hasShadow = (try? c.decodeIfPresent(Bool.self, forKey: .hasShadow)) ?? d.hasShadow
        hasBorder = (try? c.decodeIfPresent(Bool.self, forKey: .hasBorder)) ?? d.hasBorder
        borderColor = (try? c.decodeIfPresent(RGBAColor.self, forKey: .borderColor)) ?? d.borderColor
        borderWidth = ((try? c.decodeIfPresent(Double.self, forKey: .borderWidth)) ?? d.borderWidth)
            .clamped(to: Self.borderWidthRange)
    }
}

extension AppearanceConfiguration {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppearanceConfiguration()
        useDynamicAppearance = (try? c.decodeIfPresent(Bool.self, forKey: .useDynamicAppearance)) ?? d.useDynamicAppearance
        staticStyle = (try? c.decodeIfPresent(AppearanceStyle.self, forKey: .staticStyle)) ?? d.staticStyle
        lightStyle = (try? c.decodeIfPresent(AppearanceStyle.self, forKey: .lightStyle)) ?? d.lightStyle
        darkStyle = (try? c.decodeIfPresent(AppearanceStyle.self, forKey: .darkStyle)) ?? d.darkStyle
        shapeKind = (try? c.decodeIfPresent(ShapeKind.self, forKey: .shapeKind)) ?? d.shapeKind
        fullShape = (try? c.decodeIfPresent(EndCaps.self, forKey: .fullShape)) ?? d.fullShape
        splitLeading = (try? c.decodeIfPresent(EndCaps.self, forKey: .splitLeading)) ?? d.splitLeading
        splitTrailing = (try? c.decodeIfPresent(EndCaps.self, forKey: .splitTrailing)) ?? d.splitTrailing
        isInset = (try? c.decodeIfPresent(Bool.self, forKey: .isInset)) ?? d.isInset
    }
}
