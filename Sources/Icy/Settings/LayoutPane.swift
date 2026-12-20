//
//  LayoutPane.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings > Menu Bar Layout: drag items between sections (LY-01 to LY-03).
struct LayoutPane: View {
    let app: AppModel
    @State private var isMoving = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Label {
                    Text("Drag items between sections to rearrange them. You can also hold \u{2318} and drag items in the menu bar itself.")
                } icon: {
                    Image(systemName: "command")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            if app.systemMenuBar.isAutoHideEnabled {
                Section {
                    stateMessage(
                        "Icy cannot arrange items in automatically hidden menu bars.",
                        systemImage: "menubar.arrow.up.rectangle",
                        action: ("Open Menu Bar Settings…", { app.systemMenuBar.openMenuBarSettings() })
                    )
                }
            } else if !app.permissions.hasScreenRecording {
                Section {
                    stateMessage(
                        "The layout editor needs Screen Recording access to show menu bar items.",
                        systemImage: "rectangle.dashed.badge.record",
                        action: ("Grant Access…", { app.permissions.requestScreenRecording() })
                    )
                }
            } else if let error = app.items.loadError {
                Section {
                    stateMessage(
                        error,
                        systemImage: "exclamationmark.triangle",
                        action: ("Try Again", { Task { await app.items.writeDiagnostics(); await app.items.refresh() } })
                    )
                }
            } else if !app.items.hasLoaded {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Loading menu bar items…")
                        Spacer()
                    }
                    .padding()
                }
            } else {
                ForEach(sections, id: \.self) { section in
                    Section(section.displayName) {
                        LayoutRow(app: app, section: section, isMoving: $isMoving, errorMessage: $errorMessage)
                    }
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                missingItemsSection
            }
        }
        .formStyle(.grouped)
        .task {
            await app.items.refresh()
            await app.images.update(items: app.items.allItems)
        }
        .overlay(alignment: .bottomTrailing) {
            if isMoving {
                ProgressView().controlSize(.small).padding()
            }
        }
    }

    private var sections: [SectionName] {
        app.menuBar.isEnabled(.alwaysHidden) ? [.visible, .hidden, .alwaysHidden] : [.visible, .hidden]
    }

    /// MB-21: explain items that should be there but aren't.
    @ViewBuilder
    private var missingItemsSection: some View {
        let missing = app.systemMenuBar.possiblyDisallowedItems(
            saved: app.settings.layout,
            present: Set(app.items.allItems.map(\.tag))
        )
        if !missing.isEmpty {
            Section("Not in the Menu Bar") {
                Text("These apps are running but their items aren't in the menu bar. macOS may have them turned off under System Settings > Menu Bar > Allow in the Menu Bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(missing, id: \.self) { tag in
                    Text(NSWorkspace.shared.urlForApplication(withBundleIdentifier: tag.namespace)
                        .map { FileManager.default.displayName(atPath: $0.path) } ?? tag.namespace)
                }
                Button("Open Menu Bar Settings…") { app.systemMenuBar.openMenuBarSettings() }
            }
        }
    }

    private func stateMessage(_ text: String, systemImage: String, action: (String, () -> Void)) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.secondary)
            Text(text).multilineTextAlignment(.center).textSelection(.enabled)
            Button(action.0, action: action.1)
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}

private struct LayoutRow: View {
    let app: AppModel
    let section: SectionName
    @Binding var isMoving: Bool
    @Binding var errorMessage: String?
    @State private var isTargeted = false

    private var items: [MenuBarItem] { app.items[section] }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    LayoutItemView(app: app, item: item)
                        .draggable(item.tag.key) {
                            LayoutItemView(app: app, item: item)
                        }
                        .dropDestination(for: String.self) { keys, _ in
                            _ = drop(keys, at: index)
                        }
                }
                // Dropping past the last item appends.
                Color.clear
                    .frame(minWidth: 40, maxWidth: .infinity, minHeight: 28)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { keys, _ in
                        drop(keys, at: items.count)
                    } isTargeted: { isTargeted = $0 }
            }
            .padding(4)
        }
        .frame(minHeight: 36)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08))
        )
        .overlay {
            if items.isEmpty {
                Text("Drag items here").font(.caption).foregroundStyle(.secondary).allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(section.displayName) section, \(items.count) items")
    }

    private func drop(_ keys: [String], at index: Int) -> Bool {
        guard let key = keys.first, let tag = ItemTag(key: key), !isMoving else { return false }
        guard let item = app.items.item(for: tag) else { return false }
        if section != .visible, !item.canBeHidden {
            errorMessage = "\(item.displayName) can't be hidden."
            return false
        }
        if !item.isMovable {
            errorMessage = "\(item.displayName) can't be moved."
            return false
        }
        let move = LayoutPlanner.move(tag, toSection: section, index: index, in: app.items.arrangement)
        isMoving = true
        errorMessage = nil
        Task {
            defer { isMoving = false }
            do {
                try await app.layoutKeeper.userMove(move)
                await app.images.update(items: app.items.allItems)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        return true
    }
}

private struct LayoutItemView: View {
    let app: AppModel
    let item: MenuBarItem

    var body: some View {
        Group {
            if let image = app.images.image(for: item.tag) {
                Image(nsImage: image)
            } else {
                Text(item.displayName).font(.caption).padding(.horizontal, 6)
            }
        }
        .frame(minWidth: 24, minHeight: 26)
        .background(RoundedRectangle(cornerRadius: 5).fill(.background.opacity(0.6)))
        .opacity(item.isMovable ? 1 : 0.5)
        .help(item.isMovable ? item.displayName : "\(item.displayName) (can't be moved)")
        .accessibilityLabel(item.displayName)
    }
}
