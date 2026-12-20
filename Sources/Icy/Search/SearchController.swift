//
//  SearchController.swift
//  Icy
//

import AppKit
import IcyCore
import Observation
import SwiftUI

/// The Spotlight-style panel listing every menu bar item (SR-01 to SR-04).
@MainActor
@Observable
final class SearchController {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private var panel: SearchPanel?
    @ObservationIgnored private var outsideClickMonitor: EventMonitor?

    var query = ""
    var selection: ItemTag?

    init(app: AppModel) {
        self.app = app
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        query = ""
        selection = nil

        let screen = NSScreen.screenWithMouse ?? NSScreen.main
        if let screen {
            let size = CGSize(width: 600, height: 420)
            let origin = CGPoint(
                x: screen.visibleFrame.midX - size.width / 2,
                y: screen.visibleFrame.maxY - size.height - screen.visibleFrame.height * 0.15
            )
            panel.setFrame(CGRect(origin: origin, size: size), display: true)
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)

        outsideClickMonitor?.stop()
        outsideClickMonitor = EventMonitor(mask: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return }
            if event.window !== panel, !panel.frame.contains(Mouse.locationAppKit) {
                self.close()
            }
        }
        outsideClickMonitor?.start()

        Task {
            await app.items.refresh()
            await app.images.update(items: app.items.allItems)
            if selection == nil { selection = results.first?.tag }
        }
    }

    func close() {
        panel?.orderOut(nil)
        outsideClickMonitor?.stop()
    }

    // MARK: Results

    struct Result: Identifiable {
        let item: MenuBarItem
        let section: SectionName
        var id: ItemTag { item.tag }
        var tag: ItemTag { item.tag }
    }

    var results: [Result] {
        let all = SectionName.allCases.reversed().flatMap { section in
            app.items[section].reversed().map { Result(item: $0, section: section) }
        }
        return FuzzyMatcher()
            .rank(all, query: query) { [$0.item.displayName, $0.item.appName, $0.item.tag.title] }
            .map(\.item)
    }

    /// SR-03: arrow keys move the selection.
    func moveSelection(by offset: Int) {
        let list = results
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.tag == selection } ?? -1
        let next = (index + offset).clamped(to: 0...(list.count - 1))
        selection = list[next].tag
    }

    /// SR-03: Return activates the selection.
    func activateSelection() {
        let list = results
        guard let result = list.first(where: { $0.tag == selection }) ?? list.first else { return }
        activate(result.item)
    }

    func activate(_ item: MenuBarItem, button: CGMouseButton = .left) {
        close()
        Task { await app.temporaryShow.show(item, clickWith: button) }
    }

    private func makePanel() -> SearchPanel {
        let panel = SearchPanel()
        panel.contentView = NSHostingView(rootView: SearchView(controller: self, app: app))
        panel.onEscape = { [weak self] in self?.close() }
        return panel
    }
}

final class SearchPanel: NSPanel {
    var onEscape: (() -> Void)?

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 600, height: 420),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        setAccessibilityLabel("Search menu bar items")
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
