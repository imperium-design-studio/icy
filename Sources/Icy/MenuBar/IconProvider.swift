//
//  IconProvider.swift
//  Icy
//

import AppKit
import IcyCore

/// Images for the Icy icon (GN-02, GN-03).
///
/// Built-in sets use SF Symbols, each with a variant for when the hidden
/// section is shown and one for when it's hidden.
enum IconProvider {
    private static func symbols(for set: IconSet) -> (hidden: String, shown: String) {
        switch set {
        case .arrow: ("arrowshape.left.fill", "arrowshape.right.fill")
        case .chevron: ("chevron.left", "chevron.right")
        case .door: ("door.left.hand.closed", "door.left.hand.open")
        case .dot, .custom: ("circle.fill", "circle")
        case .ellipsis: ("ellipsis.circle.fill", "ellipsis.circle")
        case .iceCube: ("cube.fill", "cube")
        case .sunglasses: ("sunglasses.fill", "sunglasses")
        }
    }

    /// The icon for the current settings and section state.
    @MainActor
    static func image(for settings: GeneralSettings, sectionShown: Bool) -> NSImage? {
        if settings.iconSet == .custom, let custom = customImage(settings) {
            return custom
        }
        return builtIn(settings.iconSet == .custom ? .dot : settings.iconSet, sectionShown: sectionShown)
    }

    static func builtIn(_ set: IconSet, sectionShown: Bool) -> NSImage? {
        let names = symbols(for: set)
        let name = sectionShown ? names.shown : names.hidden
        let pointSize: CGFloat = set == .dot ? 7 : 14
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Icy")?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        return image
    }

    /// Loads the custom image from its security-scoped bookmark and scales
    /// it to fit the menu bar.
    @MainActor
    static func customImage(_ settings: GeneralSettings) -> NSImage? {
        guard let data = settings.customIconBookmark else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI], bookmarkDataIsStale: &isStale),
              let image = NSImage(contentsOf: url),
              image.size.width > 0, image.size.height > 0
        else {
            return nil
        }
        let ratio = max(image.size.width / 22, image.size.height / 16)
        let size = CGSize(width: image.size.width / ratio, height: image.size.height / ratio)
        let resized = NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
        resized.isTemplate = settings.customIconIsTemplate
        return resized
    }

    /// Makes bookmark data for a chosen image file.
    static func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
}
