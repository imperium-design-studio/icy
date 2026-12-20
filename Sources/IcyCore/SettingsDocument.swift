//
//  SettingsDocument.swift
//  IcyCore
//

import Foundation

/// Every persisted setting, stored as one versioned JSON document.
///
/// When the shape of the document changes, bump ``currentVersion`` and
/// add a step to ``SettingsMigrator`` (MG-01).
public struct SettingsDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    public var version = SettingsDocument.currentVersion
    public var general = GeneralSettings()
    public var advanced = AdvancedSettings()
    public var hotkeys = HotkeySettings()
    public var appearance = AppearanceConfiguration()
    public var layout = SavedLayout()
    /// Whether the user finished or skipped permissions onboarding.
    public var hasCompletedOnboarding = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SettingsDocument()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? d.version
        general = (try? c.decodeIfPresent(GeneralSettings.self, forKey: .general)) ?? d.general
        advanced = (try? c.decodeIfPresent(AdvancedSettings.self, forKey: .advanced)) ?? d.advanced
        hotkeys = (try? c.decodeIfPresent(HotkeySettings.self, forKey: .hotkeys)) ?? d.hotkeys
        appearance = (try? c.decodeIfPresent(AppearanceConfiguration.self, forKey: .appearance)) ?? d.appearance
        layout = (try? c.decodeIfPresent(SavedLayout.self, forKey: .layout)) ?? d.layout
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
    }
}

/// Upgrades settings documents written by older versions of Icy.
public enum SettingsMigrator {
    public enum MigrationError: Error, Equatable {
        /// The document was written by a newer Icy than this one.
        case unsupportedFutureVersion(Int)
        /// The data isn't a JSON object.
        case malformed
    }

    /// Decodes a document, running every migration step it needs.
    public static func load(from data: Data) throws -> SettingsDocument {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MigrationError.malformed
        }
        let version = object["version"] as? Int ?? 1
        if version > SettingsDocument.currentVersion {
            throw MigrationError.unsupportedFutureVersion(version)
        }
        if version < 2 {
            object = try migrateV1ToV2(object)
        }
        let migrated = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(SettingsDocument.self, from: migrated)
    }

    /// Encodes a document for storage.
    public static func encode(_ document: SettingsDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var document = document
        document.version = SettingsDocument.currentVersion
        return try encoder.encode(document)
    }

    /// Version 1 stored a single appearance style (``AppearanceConfigurationV1``).
    /// Version 2 splits it into static, light and dark styles.
    static func migrateV1ToV2(_ object: [String: Any]) throws -> [String: Any] {
        var object = object
        if let appearance = object["appearance"] {
            let data = try JSONSerialization.data(withJSONObject: appearance)
            let v1 = try JSONDecoder().decode(AppearanceConfigurationV1.self, from: data)
            let v2 = try JSONEncoder().encode(v1.migrated())
            object["appearance"] = try JSONSerialization.jsonObject(with: v2)
        }
        object["version"] = 2
        return object
    }
}
