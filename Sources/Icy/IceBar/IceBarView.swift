//
//  IceBarView.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI

struct IceBarView: View {
    let app: AppModel

    private var items: [MenuBarItem] {
        guard let section = app.iceBar.section else { return [] }
        return app.items[section]
    }

    private var foreground: Color {
        app.iceBar.colorSample?.isBright == true ? .black : .white
    }

    var body: some View {
        Group {
            if !ScreenCapture.hasPermission {
                // IB-06: explain instead of showing a blank bar.
                Label("Icy needs Screen Recording access to show items here.", systemImage: "rectangle.dashed.badge.record")
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .foregroundStyle(foreground)
            } else if items.isEmpty {
                Text(app.items.hasLoaded ? "No items in this section" : "Loading menu bar items…")
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .foregroundStyle(foreground)
            } else {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        IceBarItemView(app: app, item: item)
                    }
                }
                .padding(.horizontal, 6)
                .frame(height: 30)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: app.iceBar.colorSample?.color ?? .windowBackgroundColor))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.primary.opacity(0.15), lineWidth: 1)
                }
        }
        .fixedSize()
    }
}

private struct IceBarItemView: View {
    let app: AppModel
    let item: MenuBarItem

    var body: some View {
        Group {
            if let image = app.images.image(for: item.tag) {
                Image(nsImage: image)
                    .interpolation(.high)
            } else {
                Text(item.displayName)
                    .font(.caption)
                    .padding(.horizontal, 6)
            }
        }
        .frame(minWidth: 22, minHeight: 24)
        .contentShape(Rectangle())
        .overlay {
            MouseClickCatcher { button in
                Task { await app.temporaryShow.show(item, clickWith: button) }
            }
        }
        .help(item.displayName)
        .accessibilityElement()
        .accessibilityLabel(item.displayName)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { Task { await app.temporaryShow.show(item, clickWith: .left) } }
    }
}

/// Reports left and right clicks, which SwiftUI gestures can't tell apart.
struct MouseClickCatcher: NSViewRepresentable {
    let onClick: (CGMouseButton) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onClick = onClick
    }

    final class CatcherView: NSView {
        var onClick: ((CGMouseButton) -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onClick?(.left)
        }

        override func rightMouseDown(with event: NSEvent) {
            onClick?(.right)
        }
    }
}
