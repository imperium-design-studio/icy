import Foundation
import Testing
@testable import IcyCore

@Suite("Settings and migrations")
struct SettingsTests {
    @Test func defaultsMatchIce() {
        let document = SettingsDocument()
        #expect(document.general.iconSet == .dot)
        #expect(document.general.autoRehide)
        #expect(document.general.rehideStrategy == .smart)
        #expect(document.general.rehideInterval == 15)
        #expect(document.advanced.showOnHoverDelay == 0.2)
        #expect(document.advanced.temporaryShowInterval == 15)
        #expect(!document.advanced.enableAlwaysHiddenSection)
        #expect(document.general.iceBarLocation == .dynamic)
    }

    @Test func roundTripsCurrentVersion() throws {
        var document = SettingsDocument()
        document.general.useIceBar = true
        document.hotkeys.bindings[.searchMenuBarItems] = KeyCombination(keyCode: KeyCodes.space, modifiers: [.command, .option])
        document.appearance.useDynamicAppearance = true
        document.appearance.darkStyle.tintKind = .gradient
        let data = try SettingsMigrator.encode(document)
        let loaded = try SettingsMigrator.load(from: data)
        #expect(loaded == document)
    }

    @Test func migratesV1AppearanceToV2() throws {
        var v1 = AppearanceConfigurationV1()
        v1.tintKind = .solid
        v1.hasBorder = true
        v1.shapeKind = .split
        let appearance = try JSONSerialization.jsonObject(with: JSONEncoder().encode(v1))
        let object: [String: Any] = ["version": 1, "appearance": appearance]
        let data = try JSONSerialization.data(withJSONObject: object)

        let loaded = try SettingsMigrator.load(from: data)
        #expect(loaded.version == 2)
        #expect(loaded.appearance.staticStyle.tintKind == .solid)
        #expect(loaded.appearance.lightStyle.hasBorder)
        #expect(loaded.appearance.darkStyle.hasBorder)
        #expect(loaded.appearance.shapeKind == .split)
        #expect(!loaded.appearance.useDynamicAppearance)
    }

    @Test func rejectsFutureVersions() throws {
        let data = try JSONSerialization.data(withJSONObject: ["version": 99])
        #expect(throws: SettingsMigrator.MigrationError.unsupportedFutureVersion(99)) {
            try SettingsMigrator.load(from: data)
        }
    }

    @Test func toleratesMissingAndUnknownKeys() throws {
        let json = #"{"version":2,"general":{"useIceBar":true,"somethingNew":1},"advanced":{"showOnHoverDelay":5}}"#
        let loaded = try SettingsMigrator.load(from: Data(json.utf8))
        #expect(loaded.general.useIceBar)
        #expect(loaded.general.showOnClick)
        #expect(loaded.advanced.showOnHoverDelay == 1) // clamped
    }

    @Test func spacingOffsetClampsAndSteps() {
        #expect(SpacingOffset.clamp(3) == 4)
        #expect(SpacingOffset.clamp(-40) == -16)
        #expect(SpacingOffset.preferenceValue(for: 0) == nil)
        #expect(SpacingOffset.preferenceValue(for: -6) == 10)
    }

    @Test func hotkeyValidation() {
        let search = KeyCombination(keyCode: KeyCodes.space, modifiers: [.command, .shift])
        #expect(KeyCombination(keyCode: KeyCodes.a, modifiers: .shift)
            .validate(against: [:], for: .toggleIceBar) == .needsModifier)
        #expect(KeyCombination(keyCode: 0x7A, modifiers: [])
            .validate(against: [:], for: .toggleIceBar) == nil)
        #expect(KeyCombination(keyCode: KeyCodes.q, modifiers: .command)
            .validate(against: [:], for: .toggleIceBar) == .reservedBySystem)
        #expect(search.validate(against: [.searchMenuBarItems: search], for: .toggleIceBar)
            == .alreadyInUse(.searchMenuBarItems))
        #expect(search.validate(against: [.searchMenuBarItems: search], for: .searchMenuBarItems) == nil)
        #expect(search.description == "⇧⌘Space")
    }

    @Test func gradientInterpolationAndStops() {
        var gradient = TintGradient.defaultGradient
        let middle = gradient.color(at: 0.5)
        #expect(abs(middle.red - 0.5) < 0.001 && abs(middle.blue - 0.5) < 0.001)
        let added = gradient.insertStop(at: 0.25)
        #expect(gradient.stops.count == 3)
        let removed = gradient.removeStop(id: added.id)
        #expect(removed)
        let firstID = gradient.stops[0].id
        let removedBelowMinimum = gradient.removeStop(id: firstID)
        #expect(!removedBelowMinimum) // keeps two
    }
}
