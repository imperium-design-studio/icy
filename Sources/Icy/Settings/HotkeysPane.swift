//
//  HotkeysPane.swift
//  Icy
//

import IcyCore
import SwiftUI

struct HotkeysPane: View {
    let app: AppModel

    var body: some View {
        Form {
            Section("Menu Bar Sections") {
                row(.toggleHiddenSection)
                row(.toggleAlwaysHiddenSection)
                    .disabled(!app.settings.advanced.enableAlwaysHiddenSection)
            }
            Section("Menu Bar Items") {
                row(.searchMenuBarItems)
            }
            Section("Other") {
                row(.toggleIceBar)
                row(.toggleApplicationMenus)
            }
            Section {
                Text("Combinations that macOS reserves can't be recorded. Press Delete while recording to clear a hotkey, or Escape to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ action: HotkeyAction) -> some View {
        LabeledContent(action.displayName) {
            HotkeyRecorder(app: app, action: action)
        }
    }
}
