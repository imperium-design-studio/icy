//
//  SettingsView.swift
//  Icy
//

import SwiftUI

/// The settings panes, in Ice's order.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, layout, appearance, hotkeys, advanced, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .layout: "Menu Bar Layout"
        case .appearance: "Menu Bar Appearance"
        case .hotkeys: "Hotkeys"
        case .advanced: "Advanced"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .layout: "rectangle.split.3x1"
        case .appearance: "paintpalette"
        case .hotkeys: "keyboard"
        case .advanced: "gearshape.2"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    let app: AppModel
    @State private var selection: SettingsPane? = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $selection) { pane in
                Label(pane.title, systemImage: pane.systemImage)
                    .tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Group {
                switch selection ?? .general {
                case .general: GeneralPane(app: app)
                case .layout: LayoutPane(app: app)
                case .appearance: AppearanceEditor(app: app)
                case .hotkeys: HotkeysPane(app: app)
                case .advanced: AdvancedPane(app: app)
                case .about: AboutPane(app: app)
                }
            }
            .navigationTitle((selection ?? .general).title)
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}
