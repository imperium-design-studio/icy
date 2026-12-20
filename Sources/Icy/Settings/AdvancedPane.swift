//
//  AdvancedPane.swift
//  Icy
//

import IcyCore
import SwiftUI

struct AdvancedPane: View {
    let app: AppModel

    private var advanced: Binding<AdvancedSettings> {
        Binding(get: { app.settings.advanced }, set: { app.settings.advanced = $0 })
    }

    var body: some View {
        Form {
            Section("Sections") {
                Toggle("Enable always-hidden section", isOn: advanced.enableAlwaysHiddenSection)
                    .help("Items in this section only appear in the Ice Bar, in search, or with Option-click or its hotkey.")
                Toggle("Show all sections when Command-dragging", isOn: advanced.showAllSectionsOnCommandDrag)
                Picker("Section divider style", selection: advanced.sectionDividerStyle) {
                    ForEach(SectionDividerStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }

            Section("Menu Bar") {
                Toggle("Hide application menus when they overlap shown items", isOn: advanced.hideApplicationMenus)
                    .help("Icy briefly becomes the active app so its empty menus replace the frontmost app's.")
                Toggle("Enable secondary context menu", isOn: advanced.enableSecondaryContextMenu)
                    .help("Right-click an empty area of the menu bar for appearance and settings shortcuts.")
            }

            Section("Diagnostics") {
                LabeledContent("macOS 27 hiding test") {
                    Button(HidingTest.isRunning ? "Running…" : "Run Test") {
                        Task { await HidingTest.run(app: app) }
                    }
                    .disabled(HidingTest.isRunning)
                }
                .help("Tries several divider widths for about 15 seconds and saves what MenuBarAgent does to ~/Library/Logs/Icy/hiding-test.txt.")
            }

            Section("Timing") {
                LabeledContent("Show on hover delay") {
                    HStack {
                        Slider(value: advanced.showOnHoverDelay, in: AdvancedSettings.showOnHoverDelayRange, step: 0.1)
                            .frame(width: 180)
                        Text(String(format: "%.1f s", app.settings.advanced.showOnHoverDelay))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Temporarily shown item delay") {
                    HStack {
                        Slider(value: advanced.temporaryShowInterval, in: AdvancedSettings.temporaryShowIntervalRange, step: 1)
                            .frame(width: 180)
                        Text("\(Int(app.settings.advanced.temporaryShowInterval)) s")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
