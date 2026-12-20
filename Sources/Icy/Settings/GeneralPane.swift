//
//  GeneralPane.swift
//  Icy
//

import AppKit
import IcyCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPane: View {
    let app: AppModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?
    @State private var isChoosingIcon = false
    @State private var pendingSpacing: Int?

    private var general: Binding<GeneralSettings> {
        Binding(get: { app.settings.general }, set: { app.settings.general = $0 })
    }

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if let launchAtLoginError {
                    Text(launchAtLoginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Icy Icon") {
                Toggle("Show Icy icon", isOn: general.showIcyIcon)
                if !app.settings.general.showIcyIcon {
                    Text("You can still open Settings by right-clicking an empty area of the menu bar, or by opening Icy again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                IconPicker(app: app, isChoosingFile: $isChoosingIcon)
                if app.settings.general.iconSet == .custom {
                    Toggle("Use template image", isOn: general.customIconIsTemplate)
                        .help("Template images follow the menu bar's light and dark appearance.")
                }
            }

            Section("Ice Bar") {
                Toggle("Use Ice Bar", isOn: general.useIceBar)
                    .help("Show hidden items in a separate bar below the menu bar, useful on screens with a notch.")
                Picker("Location", selection: general.iceBarLocation) {
                    ForEach(IceBarLocation.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .disabled(!app.settings.general.useIceBar)
            }

            Section("Show Hidden Items") {
                Toggle("Show on click", isOn: general.showOnClick)
                    .help("Click an empty area of the menu bar.")
                Toggle("Show on hover", isOn: general.showOnHover)
                    .help("Hover over an empty area of the menu bar.")
                Toggle("Show on scroll", isOn: general.showOnScroll)
                    .help("Scroll or swipe in the menu bar.")
            }

            Section("Rehide") {
                Toggle("Automatically rehide", isOn: general.autoRehide)
                Picker("Strategy", selection: general.rehideStrategy) {
                    ForEach(RehideStrategy.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .disabled(!app.settings.general.autoRehide)
                if app.settings.general.rehideStrategy == .timed {
                    LabeledContent("Interval") {
                        HStack {
                            Slider(value: general.rehideInterval, in: GeneralSettings.rehideIntervalRange, step: 1)
                                .frame(width: 180)
                            Text("\(Int(app.settings.general.rehideInterval)) s")
                                .monospacedDigit()
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                    .disabled(!app.settings.general.autoRehide)
                }
                Text(strategyDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                spacingControls
            } header: {
                Text("Menu Bar Item Spacing")
            } footer: {
                Text("Applying relaunches every app that has a menu bar item. Some system items may not update until you log out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isChoosingIcon, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            if let bookmark = IconProvider.bookmark(for: url) {
                app.settings.general.customIconBookmark = bookmark
                app.settings.general.iconSet = .custom
            }
        }
    }

    private var strategyDescription: String {
        switch app.settings.general.rehideStrategy {
        case .smart: "Hides when you click outside the menu bar or switch spaces."
        case .timed: "Hides a set time after the pointer leaves the menu bar."
        case .focusedApp: "Hides when you switch to another app."
        }
    }

    @ViewBuilder
    private var spacingControls: some View {
        let value = pendingSpacing ?? app.settings.general.itemSpacingOffset
        LabeledContent("Spacing") {
            HStack {
                Text("Narrow").font(.caption).foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { Double(value) }, set: { pendingSpacing = SpacingOffset.clamp(Int($0)) }),
                    in: Double(SpacingOffset.range.lowerBound)...Double(SpacingOffset.range.upperBound),
                    step: Double(SpacingOffset.step)
                )
                .frame(width: 200)
                Text("Wide").font(.caption).foregroundStyle(.secondary)
                Text(value > 0 ? "+\(value)" : "\(value)")
                    .monospacedDigit()
                    .frame(width: 32, alignment: .trailing)
            }
        }
        HStack {
            if app.spacing.isApplying {
                ProgressView().controlSize(.small)
                Text("Relaunching apps…").font(.caption)
            } else if let message = app.spacing.lastResultMessage {
                Text(message).font(.caption).foregroundStyle(app.spacing.failedApps.isEmpty ? Color.secondary : Color.orange)
            }
            Spacer()
            Button("Reset") {
                pendingSpacing = nil
                Task { await app.spacing.reset() }
            }
            .disabled(app.spacing.isApplying)
            Button("Apply") {
                let offset = value
                app.settings.general.itemSpacingOffset = offset
                pendingSpacing = nil
                Task { await app.spacing.apply(offset: offset) }
            }
            .disabled(app.spacing.isApplying || value == app.spacing.appliedOffset)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct IconPicker: View {
    let app: AppModel
    @Binding var isChoosingFile: Bool

    var body: some View {
        LabeledContent("Icon") {
            HStack(spacing: 6) {
                ForEach(IconSet.builtIn, id: \.self) { set in
                    iconButton(set)
                }
                Button {
                    isChoosingFile = true
                } label: {
                    Group {
                        if let custom = IconProvider.customImage(app.settings.general) {
                            Image(nsImage: custom)
                        } else {
                            Image(systemName: "photo")
                        }
                    }
                    .frame(width: 28, height: 24)
                }
                .buttonStyle(.plain)
                .padding(2)
                .background(selectionBackground(app.settings.general.iconSet == .custom))
                .help("Choose an image…")
                .accessibilityLabel("Custom icon")
                .contextMenu {
                    if app.settings.general.customIconBookmark != nil {
                        Button("Use Last Custom Icon") { app.settings.general.iconSet = .custom }
                    }
                    Button("Choose Image…") { isChoosingFile = true }
                }
            }
        }
    }

    private func iconButton(_ set: IconSet) -> some View {
        Button {
            app.settings.general.iconSet = set
        } label: {
            Group {
                if let image = IconProvider.builtIn(set, sectionShown: false) {
                    Image(nsImage: image)
                }
            }
            .frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .padding(2)
        .background(selectionBackground(app.settings.general.iconSet == set))
        .help(set.displayName)
        .accessibilityLabel(set.displayName)
    }

    private func selectionBackground(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(selected ? 1 : 0.4)))
    }
}
