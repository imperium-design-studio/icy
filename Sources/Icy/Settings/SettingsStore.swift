//
//  SettingsStore.swift
//  Icy
//

import Foundation
import IcyCore
import Observation
import os

/// Owns the settings document and writes it to UserDefaults on change.
@MainActor
@Observable
final class SettingsStore {
    static let defaultsKey = "IcySettings"

    private let defaults: UserDefaults
    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "Settings")
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Called after every change with the old and new documents.
    @ObservationIgnored var onChange: ((_ old: SettingsDocument, _ new: SettingsDocument) -> Void)?

    var document: SettingsDocument {
        didSet {
            guard document != oldValue else { return }
            scheduleSave()
            onChange?(oldValue, document)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.defaultsKey) {
            do {
                document = try SettingsMigrator.load(from: data)
            } catch {
                logger.error("Couldn't load settings, using defaults: \(error.localizedDescription)")
                // Keep the unreadable data so a newer Icy can still use it.
                defaults.set(data, forKey: Self.defaultsKey + ".unreadable")
                document = SettingsDocument()
            }
        } else {
            document = SettingsDocument()
        }
    }

    var general: GeneralSettings {
        get { document.general }
        set { document.general = newValue }
    }

    var advanced: AdvancedSettings {
        get { document.advanced }
        set { document.advanced = newValue }
    }

    var hotkeys: HotkeySettings {
        get { document.hotkeys }
        set { document.hotkeys = newValue }
    }

    var appearance: AppearanceConfiguration {
        get { document.appearance }
        set { document.appearance = newValue }
    }

    var layout: SavedLayout {
        get { document.layout }
        set { document.layout = newValue }
    }

    /// Coalesces rapid changes, such as dragging a slider.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        do {
            let data = try SettingsMigrator.encode(document)
            defaults.set(data, forKey: Self.defaultsKey)
        } catch {
            logger.error("Couldn't save settings: \(error.localizedDescription)")
        }
    }
}
