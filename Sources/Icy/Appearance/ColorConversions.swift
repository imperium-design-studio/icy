//
//  ColorConversions.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI

extension RGBAColor {
    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var color: Color {
        Color(nsColor: nsColor)
    }

    init(_ color: NSColor) {
        let srgb = color.usingColorSpace(.sRGB) ?? .black
        self.init(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent, alpha: srgb.alphaComponent)
    }

    init(_ color: Color) {
        self.init(NSColor(color))
    }
}

extension TintGradient {
    var nsGradient: NSGradient? {
        let stops = sortedStops
        guard stops.count >= 2 else { return nil }
        var locations = stops.map { CGFloat($0.location) }
        return NSGradient(colors: stops.map(\.color.nsColor), atLocations: &locations, colorSpace: .sRGB)
    }
}
