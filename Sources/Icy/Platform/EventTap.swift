//
//  EventTap.swift
//  Icy
//

import AppKit

/// A Quartz event tap that runs its handler on the main run loop.
///
/// Return the event (possibly modified) to pass it on, or `nil` to drop
/// it. Listen-only taps ignore the return value.
@MainActor
final class EventTap {
    enum Location {
        case hid
        case session
        case annotatedSession
        case pid(pid_t)
    }

    typealias Handler = @MainActor (EventTap, CGEvent) -> CGEvent?

    let label: String
    private let handler: Handler
    private var machPort: CFMachPort?
    private var source: CFRunLoopSource?

    /// Creates a tap. It starts disabled.
    init(
        label: String,
        types: [CGEventType],
        location: Location,
        placement: CGEventTapPlacement = .headInsertEventTap,
        listenOnly: Bool,
        handler: @escaping Handler
    ) {
        self.label = label
        self.handler = handler

        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        let options: CGEventTapOptions = listenOnly ? .listenOnly : .defaultTap
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
            nonisolated(unsafe) var result: Unmanaged<CGEvent>?
            nonisolated(unsafe) let event = event
            MainActor.assumeIsolated {
                result = tap.handle(type: type, event: event)
            }
            return result
        }

        switch location {
        case .pid(let pid):
            machPort = CGEvent.tapCreateForPid(
                pid: pid, place: placement, options: options, eventsOfInterest: mask,
                callback: callback, userInfo: refcon
            )
        case .hid, .session, .annotatedSession:
            let tap: CGEventTapLocation = switch location {
            case .hid: .cghidEventTap
            case .annotatedSession: .cgAnnotatedSessionEventTap
            default: .cgSessionEventTap
            }
            machPort = CGEvent.tapCreate(
                tap: tap, place: placement, options: options, eventsOfInterest: mask,
                callback: callback, userInfo: refcon
            )
        }

        if let machPort {
            source = CFMachPortCreateRunLoopSource(nil, machPort, 0)
            if let source {
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CGEvent.tapEnable(tap: machPort, enable: false)
        }
    }

    isolated deinit {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let machPort {
            CGEvent.tapEnable(tap: machPort, enable: false)
            CFMachPortInvalidate(machPort)
        }
    }

    var isValid: Bool { machPort != nil }

    var isEnabled: Bool {
        machPort.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    func enable() {
        if let machPort { CGEvent.tapEnable(tap: machPort, enable: true) }
    }

    func disable() {
        if let machPort { CGEvent.tapEnable(tap: machPort, enable: false) }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables taps that take too long; turn it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            enable()
            return Unmanaged.passUnretained(event)
        }
        guard let result = handler(self, event) else {
            return nil
        }
        return Unmanaged.passUnretained(result)
    }
}
