//
//  ItemTag.swift
//  IcyCore
//

/// A stable identifier for a menu bar item that survives relaunches of
/// the item's app and reboots.
///
/// The namespace is the bundle identifier (or process name) of the app
/// that owns the item, and the title is the title of the item's window,
/// which AppKit derives from the status item's autosave name.
public struct ItemTag: Hashable, Codable, Sendable, CustomStringConvertible {
    /// The bundle identifier or process name of the owning app.
    public var namespace: String
    /// The title of the item's window.
    public var title: String

    public init(namespace: String, title: String) {
        self.namespace = namespace
        self.title = title
    }

    /// Creates a tag from a key produced by ``key``.
    public init?(key: String) {
        guard let separator = key.firstIndex(of: "\u{1F}") else {
            return nil
        }
        self.namespace = String(key[..<separator])
        self.title = String(key[key.index(after: separator)...])
    }

    /// A single string that uniquely encodes the tag.
    public var key: String {
        namespace + "\u{1F}" + title
    }

    public var description: String {
        title.isEmpty ? namespace : "\(namespace):\(title)"
    }

    /// Whether the tag was generated for an item whose owner couldn't be
    /// determined. Such tags are only valid for the current session and
    /// are never persisted.
    public var isEphemeral: Bool {
        namespace.hasPrefix(ItemTag.ephemeralPrefix)
    }

    /// The prefix used for namespaces of items with an unknown owner.
    public static let ephemeralPrefix = "ephemeral."

    /// Creates a session-only tag for an item whose owner is unknown.
    public static func ephemeral(windowID: UInt32, title: String) -> ItemTag {
        ItemTag(namespace: "\(ephemeralPrefix)\(windowID)", title: title)
    }
}

// MARK: - Known system items

extension ItemTag {
    public static let controlCenterNamespace = "com.apple.controlcenter"
    public static let systemUIServerNamespace = "com.apple.systemuiserver"

    /// The clock. macOS doesn't allow moving it.
    public static let clock = ItemTag(namespace: controlCenterNamespace, title: "Clock")
    /// The Control Center item. macOS doesn't allow moving it.
    public static let controlCenter = ItemTag(namespace: controlCenterNamespace, title: "BentoBox-0")
    /// The camera and microphone indicator. Can't be hidden.
    public static let audioVideoModule = ItemTag(namespace: controlCenterNamespace, title: "AudioVideoModule")
    /// The FaceTime indicator. Can't be hidden.
    public static let faceTime = ItemTag(namespace: controlCenterNamespace, title: "FaceTime")
    /// The screen recording indicator. Can't be hidden.
    public static let screenCaptureUI = ItemTag(namespace: "com.apple.screencaptureui", title: "Item-0")

    /// Items that macOS doesn't allow to be moved.
    public static let immovable: Set<ItemTag> = [clock, controlCenter]

    /// Privacy indicators that must always stay visible.
    public static let nonHideable: Set<ItemTag> = [audioVideoModule, faceTime, screenCaptureUI]

    /// Whether the item can be moved with Command-drag.
    public var isMovable: Bool {
        !ItemTag.immovable.contains(self)
    }

    /// Whether the item can be placed in a hidden section.
    public var canBeHidden: Bool {
        !ItemTag.nonHideable.contains(self) && title != "AudioVideoModule"
    }

    /// Whether the item is one of the system's Control Center groups,
    /// which respond to events a little more slowly.
    public var isControlCenterGroup: Bool {
        namespace == ItemTag.controlCenterNamespace && title.hasPrefix("BentoBox")
    }

    /// A display name derived from the tag when the owning app's name is
    /// unavailable or unhelpful.
    public var fallbackDisplayName: String {
        var name = title
        if namespace == ItemTag.controlCenterNamespace || namespace == ItemTag.systemUIServerNamespace {
            if let range = name.range(of: "com.apple.menuextra.") {
                name.removeSubrange(range)
            }
            return ItemTag.splitCamelCase(name)
        }
        return name.isEmpty ? namespace : name
    }

    /// Inserts spaces into camel-cased words: "WiFiStatus" -> "Wi Fi Status".
    static func splitCamelCase(_ string: String) -> String {
        var result = ""
        var previous: Character?
        for character in string {
            if let previous, character.isUppercase, previous.isLowercase {
                result.append(" ")
            }
            result.append(character)
            previous = character
        }
        return result
    }
}
