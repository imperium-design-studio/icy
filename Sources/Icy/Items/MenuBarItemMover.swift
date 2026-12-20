//
//  MenuBarItemMover.swift
//  Icy
//

import AppKit
import IcyCore
import os

/// Moves and clicks other apps' menu bar items with synthetic events.
///
/// There is no public API for this. A move is a synthetic Command-drag:
/// a mouse-down on the item and a mouse-up next to the destination. Each
/// event is first posted to the session event tap, and once a listening
/// tap confirms it went through, posted again directly to the process
/// that owns the item's window. Waiting on that confirmation keeps the
/// down and up events strictly ordered, which the window server needs to
/// treat them as a drag.
@MainActor
final class MenuBarItemMover {
    enum MoveError: LocalizedError {
        case notMovable(String)
        case missingAccessibility
        case itemNotFound
        case eventCreationFailed
        case deliveryTimedOut
        case noResponse(String)
        case cancelled
        case unsupportedOnThisMacOS

        var errorDescription: String? {
            switch self {
            case .notMovable(let name): "\(name) can't be moved."
            case .missingAccessibility: "Icy needs Accessibility access to move items."
            case .itemNotFound: "The item is no longer in the menu bar."
            case .eventCreationFailed: "Couldn't create the events to move the item."
            case .deliveryTimedOut: "The system didn't deliver the move events in time."
            case .noResponse(let name): "\(name) didn't respond to the move."
            case .cancelled: "The move was cancelled."
            case .unsupportedOnThisMacOS: "Moving items isn't supported on this version of macOS yet."
            }
        }
    }

    /// Where to drop an item.
    enum Destination {
        case leftOf(MenuBarItem)
        case rightOf(MenuBarItem)

        var target: MenuBarItem {
            switch self {
            case .leftOf(let item), .rightOf(let item): item
            }
        }
    }

    private let logger = Logger(subsystem: Constants.bundleIdentifier, category: "Mover")

    /// Whether a move or click is running. Item refreshes and input
    /// handling pause while this is set.
    private(set) var isBusy = false
    /// When the last move finished.
    private(set) var lastMoveDate = Date.distantPast

    /// Pauses and resumes Icy's own input handling so synthetic events
    /// don't trigger show-on-click and similar features.
    var onBusyChanged: ((Bool) -> Void)?

    /// Learned per-item response times, so slow items get more time.
    private var responseTimeouts = [ItemTag: Duration]()

    // MARK: Moving

    func move(_ item: MenuBarItem, to destination: Destination) async throws {
        guard item.tag.isMovable else { throw MoveError.notMovable(item.displayName) }
        // Items found through Accessibility (macOS 27) have no window to
        // send move events to yet.
        guard !item.hasSyntheticWindowID else { throw MoveError.unsupportedOnThisMacOS }
        guard AX.isTrusted else { throw MoveError.missingAccessibility }

        try await waitForUserIdle()
        setBusy(true)
        defer {
            setBusy(false)
            lastMoveDate = .now
        }

        let cursor = Mouse.locationCG
        defer {
            if let cursor { Mouse.warp(to: cursor) }
        }

        for attempt in 1...5 {
            try Task.checkCancellation()
            if try isInPlace(item, destination) {
                return
            }
            do {
                try await postMove(item, destination)
                if try isInPlace(item, destination) {
                    return
                }
                logger.debug("Attempt \(attempt) left \(item.tag) out of place")
            } catch let error as MoveError {
                logger.debug("Attempt \(attempt) for \(item.tag) failed: \(error.localizedDescription)")
                if attempt == 5 { throw error }
            }
            try await Task.sleep(for: .milliseconds(30 * attempt))
        }
        if try !isInPlace(item, destination) {
            throw MoveError.noResponse(item.displayName)
        }
    }

    private func isInPlace(_ item: MenuBarItem, _ destination: Destination) throws -> Bool {
        guard let itemBounds = item.currentBounds,
              let targetBounds = destination.target.currentBounds
        else {
            throw MoveError.itemNotFound
        }
        switch destination {
        case .leftOf: return abs(itemBounds.maxX - targetBounds.minX) <= 1
        case .rightOf: return abs(itemBounds.minX - targetBounds.maxX) <= 1
        }
    }

    private func postMove(_ item: MenuBarItem, _ destination: Destination) async throws {
        guard let itemBounds = item.currentBounds,
              let targetBounds = destination.target.currentBounds
        else {
            throw MoveError.itemNotFound
        }

        // The drop point is just inside the target's near edge. Which edge
        // depends on the direction of travel.
        var start: CGPoint
        var end: CGPoint
        switch destination {
        case .leftOf:
            start = CGPoint(x: targetBounds.minX, y: targetBounds.minY)
            end = start
            if itemBounds.maxX <= targetBounds.minX {
                end.x -= itemBounds.width // moving right
            } else {
                start.x -= 1 // moving left
            }
        case .rightOf:
            start = CGPoint(x: targetBounds.maxX, y: targetBounds.minY)
            end = start
            if itemBounds.minX <= targetBounds.maxX {
                end.x -= itemBounds.width // moving right
            } else {
                start.x += 1 // moving left
            }
        }

        guard
            let source = CGEventSource(stateID: .combinedSessionState),
            let down = Self.event(.leftMouseDown, at: start, window: item.windowID, source: source, command: true),
            let up = Self.event(.leftMouseUp, at: end, window: destination.target.windowID, source: source, command: false)
        else {
            throw MoveError.eventCreationFailed
        }

        let timeout = responseTimeouts[item.tag] ?? (item.tag.isControlCenterGroup ? .milliseconds(120) : .milliseconds(60))
        var origin = itemBounds.origin
        let clock = ContinuousClock()
        let started = clock.now

        do {
            try await deliver(down, to: item.ownerPID, timeout: timeout)
            origin = try await waitForMovement(of: item, from: origin, timeout: timeout)
            try await deliver(up, to: item.ownerPID, timeout: timeout)
            // A second mouse-up keeps an item from getting stuck mid-drag.
            try await deliver(up, to: item.ownerPID, timeout: timeout)
            _ = try? await waitForMovement(of: item, from: origin, timeout: timeout)
            learn(clock.now - started, for: item.tag, succeeded: true)
        } catch {
            // Always release the drag, even after a failure.
            try? await deliver(up, to: item.ownerPID, timeout: .milliseconds(100))
            try? await deliver(up, to: item.ownerPID, timeout: .milliseconds(100))
            learn(timeout, for: item.tag, succeeded: false)
            throw error
        }
    }

    private func learn(_ duration: Duration, for tag: ItemTag, succeeded: Bool) {
        let current = responseTimeouts[tag] ?? .milliseconds(60)
        let next = succeeded ? (current + duration) / 2 : current + current / 2
        responseTimeouts[tag] = min(max(next, .milliseconds(30)), .milliseconds(250))
    }

    /// Waits until the item's origin changes, returning the new origin.
    private func waitForMovement(of item: MenuBarItem, from origin: CGPoint, timeout: Duration) async throws -> CGPoint {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let bounds = item.currentBounds, bounds.origin != origin {
                return bounds.origin
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw MoveError.noResponse(item.displayName)
    }

    // MARK: Clicking

    /// Opens an item's menu: through Accessibility when possible, with
    /// synthetic mouse events as the fallback.
    func click(_ item: MenuBarItem, button: CGMouseButton) async throws {
        guard AX.isTrusted else { throw MoveError.missingAccessibility }
        let action = button == .right ? "AXShowMenu" : kAXPressAction
        if await ItemSourceResolver.shared.perform(action, on: item) {
            return
        }
        if button == .right, await ItemSourceResolver.shared.perform(kAXPressAction, on: item) {
            return
        }

        try await waitForUserIdle()
        setBusy(true)
        defer { setBusy(false) }

        guard let bounds = item.currentBounds else { throw MoveError.itemNotFound }
        let point = CGPoint(x: bounds.midX, y: bounds.midY)
        let (downType, upType): (CGEventType, CGEventType) = switch button {
        case .right: (.rightMouseDown, .rightMouseUp)
        case .center: (.otherMouseDown, .otherMouseUp)
        default: (.leftMouseDown, .leftMouseUp)
        }
        guard
            let source = CGEventSource(stateID: .combinedSessionState),
            let down = Self.event(downType, at: point, window: item.windowID, source: source, command: false, button: button),
            let up = Self.event(upType, at: point, window: item.windowID, source: source, command: false, button: button)
        else {
            throw MoveError.eventCreationFailed
        }
        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)
        let cursor = Mouse.locationCG
        defer { if let cursor { Mouse.warp(to: cursor) } }
        try await deliver(down, to: item.ownerPID, timeout: .milliseconds(150))
        try await deliver(up, to: item.ownerPID, timeout: .milliseconds(150))
    }

    // MARK: Events

    private static let windowIDField = CGEventField(rawValue: 0x33)! // swiftlint:disable:this force_unwrapping

    private static func event(
        _ type: CGEventType,
        at location: CGPoint,
        window: CGWindowID,
        source: CGEventSource,
        command: Bool,
        button: CGMouseButton = .left
    ) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: button) else {
            return nil
        }
        event.flags = command ? .maskCommand : []
        // A unique marker so taps can recognize this exact event.
        event.setIntegerValueField(.eventSourceUserData, value: Int64.random(in: 1...Int64.max))
        let windowValue = Int64(window)
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: windowValue)
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: windowValue)
        if command || type == .leftMouseUp {
            event.setIntegerValueField(windowIDField, value: windowValue)
        }
        return event
    }

    /// Posts an event to the session tap, waits until a listening tap
    /// sees it, then posts it to the owning process and waits for that
    /// delivery too.
    private func deliver(_ event: CGEvent, to pid: pid_t, timeout: Duration) async throws {
        let marker = event.getIntegerValueField(.eventSourceUserData)
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))

        try await post(event, marker: marker, timeout: timeout, observeAt: .session, placement: .tailAppendEventTap) {
            event.post(tap: .cgSessionEventTap)
        }
        try await post(event, marker: marker, timeout: timeout, observeAt: .pid(pid), placement: .headInsertEventTap) {
            event.postToPid(pid)
        }
    }

    /// Runs `send` and waits until a listen-only tap at `location` sees
    /// an event carrying `marker`.
    private func post(
        _ event: CGEvent,
        marker: Int64,
        timeout: Duration,
        observeAt location: EventTap.Location,
        placement: CGEventTapPlacement,
        send: @escaping () -> Void
    ) async throws {
        var tap: EventTap?
        defer {
            tap?.disable()
            tap = nil
        }
        let seen: Bool = await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            let resume: @MainActor (Bool) -> Void = { value in
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: value)
            }
            let observer = EventTap(
                label: "Mover observer",
                types: [event.type],
                location: location,
                placement: placement,
                listenOnly: true
            ) { _, observed in
                if observed.getIntegerValueField(.eventSourceUserData) == marker {
                    resume(true)
                }
                return observed
            }
            tap = observer
            guard observer.isValid else {
                // Without a tap there's nothing to wait on; send and go.
                send()
                resume(true)
                return
            }
            observer.enable()
            send()
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                resume(false)
            }
        }
        if !seen {
            throw MoveError.deliveryTimedOut
        }
    }

    // MARK: Helpers

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        onBusyChanged?(busy)
    }

    /// Waits briefly for the user to release mouse buttons, so a synthetic
    /// drag doesn't collide with a real one.
    private func waitForUserIdle() async throws {
        for _ in 0..<50 where Mouse.isButtonDown {
            try await Task.sleep(for: .milliseconds(20))
        }
        if Mouse.isButtonDown { throw MoveError.cancelled }
    }
}

/// Guards a continuation against being resumed twice.
@MainActor
private final class ResumeOnce {
    var done = false
}
