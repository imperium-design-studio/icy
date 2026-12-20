//
//  EventMonitor.swift
//  Icy
//

import AppKit

/// An NSEvent monitor that sees events both inside and outside Icy.
@MainActor
final class EventMonitor {
    typealias Handler = @MainActor (NSEvent) -> Void

    private let mask: NSEvent.EventTypeMask
    private let handler: Handler
    private var globalMonitor: Any?
    private var localMonitor: Any?

    init(mask: NSEvent.EventTypeMask, handler: @escaping Handler) {
        self.mask = mask
        self.handler = handler
    }

    isolated deinit {
        stop()
    }

    var isRunning: Bool { globalMonitor != nil }

    func start() {
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handler(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handler(event) }
            return event
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }
}
