import Foundation
import Testing
@testable import IcyCore

private func tag(_ name: String) -> ItemTag {
    ItemTag(namespace: "com.example.\(name)", title: "Item-0")
}

private func arrangement(
    alwaysHidden: [String] = [],
    hidden: [String] = [],
    visible: [String] = []
) -> Arrangement {
    Arrangement(sections: [
        .alwaysHidden: alwaysHidden.map(tag),
        .hidden: hidden.map(tag),
        .visible: visible.map(tag),
    ])
}

/// Applies every move and returns the result.
private func simulate(_ moves: [PlannedMove], on start: Arrangement, alwaysHidden: Bool) -> Arrangement {
    moves.reduce(start) { LayoutPlanner.apply($1, to: $0, alwaysHiddenEnabled: alwaysHidden) }
}

@Suite("Layout planner")
struct LayoutPlannerTests {
    @Test func noMovesWhenAlreadyInPlace() {
        let current = arrangement(hidden: ["a", "b"], visible: ["c"])
        let moves = LayoutPlanner.moves(from: current, to: current, alwaysHiddenEnabled: false)
        #expect(moves.isEmpty)
    }

    @Test func reachesTargetFromScrambledState() {
        let current = arrangement(alwaysHidden: ["e"], hidden: ["c", "a"], visible: ["d", "b"])
        let target = arrangement(alwaysHidden: ["a"], hidden: ["b", "c"], visible: ["d", "e"])
        let moves = LayoutPlanner.moves(from: current, to: target, alwaysHiddenEnabled: true)
        let result = simulate(moves, on: current, alwaysHidden: true)
        #expect(result == target)
        // Each item moves at most once.
        #expect(Set(moves.map(\.item)).count == moves.count)
    }

    @Test func reAddedItemNeedsOneMove() {
        // macOS re-adds "x" at the far left, in always-hidden.
        let saved = SavedLayout(sections: [
            .alwaysHidden: [tag("z")],
            .hidden: [tag("a"), tag("b")],
            .visible: [tag("x"), tag("c")],
        ])
        let current = arrangement(alwaysHidden: ["x", "z"], hidden: ["a", "b"], visible: ["c"])
        let target = LayoutPlanner.targetArrangement(
            current: current, saved: saved, restoring: [tag("x")], alwaysHiddenEnabled: true
        )
        #expect(target == arrangement(alwaysHidden: ["z"], hidden: ["a", "b"], visible: ["x", "c"]))
        let moves = LayoutPlanner.moves(from: current, to: target, alwaysHiddenEnabled: true)
        #expect(moves == [PlannedMove(item: tag("x"), target: .leftOf(.item(tag("c"))))])
    }

    @Test func immovableItemsNeverMove() {
        var current = arrangement(hidden: ["a"], visible: ["b"])
        current[.visible].append(.clock)
        var target = arrangement(hidden: ["b"], visible: ["a"])
        target[.visible].insert(.clock, at: 0)
        let moves = LayoutPlanner.moves(from: current, to: target, alwaysHiddenEnabled: false)
        #expect(!moves.contains { $0.item == .clock })
    }

    @Test func savedAlwaysHiddenFallsBackToHiddenWhenDisabled() {
        let saved = SavedLayout(sections: [.alwaysHidden: [tag("a")], .hidden: [], .visible: [tag("b")]])
        let current = arrangement(visible: ["a", "b"])
        let target = LayoutPlanner.targetArrangement(
            current: current, saved: saved, restoring: [tag("a"), tag("b")], alwaysHiddenEnabled: false
        )
        #expect(target[.hidden] == [tag("a")])
        #expect(target[.visible] == [tag("b")])
    }

    @Test func privacyIndicatorsStayVisible() {
        let saved = SavedLayout(sections: [.hidden: [.faceTime]])
        var current = arrangement(visible: ["a"])
        current[.visible].insert(.faceTime, at: 0)
        let target = LayoutPlanner.targetArrangement(
            current: current, saved: saved, restoring: [.faceTime], alwaysHiddenEnabled: false
        )
        #expect(target[.hidden].isEmpty)
        #expect(target[.visible].contains(.faceTime))
    }

    @Test func mergeKeepsAbsentItems() {
        let saved = SavedLayout(sections: [.hidden: [tag("a"), tag("gone"), tag("b")]])
        let current = arrangement(hidden: ["b", "a"])
        let merged = saved.merging(current)
        #expect(merged[.hidden] == [tag("b"), tag("a"), tag("gone")])
    }

    @Test func mergeDropsEphemeralItems() {
        let saved = SavedLayout()
        var current = arrangement(visible: ["a"])
        current[.visible].append(.ephemeral(windowID: 42, title: "Item-0"))
        let merged = saved.merging(current)
        #expect(merged[.visible] == [tag("a")])
    }

    @Test func editorMoveIntoEmptySectionUsesDivider() {
        let current = arrangement(hidden: [], visible: ["a", "b"])
        let move = LayoutPlanner.move(tag("a"), toSection: .hidden, index: 0, in: current)
        #expect(move.target == .leftOf(.divider(.hidden)))
        let result = LayoutPlanner.apply(move, to: current, alwaysHiddenEnabled: false)
        #expect(result == arrangement(hidden: ["a"], visible: ["b"]))
    }

    @Test func savedLayoutRoundTrips() throws {
        let saved = SavedLayout(sections: [.hidden: [tag("a")], .visible: [tag("b")]])
        let data = try JSONEncoder().encode(saved)
        #expect(try JSONDecoder().decode(SavedLayout.self, from: data) == saved)
    }

    @Test func tagKeyRoundTrips() {
        let original = ItemTag(namespace: "com.example.app", title: "Item:1")
        #expect(ItemTag(key: original.key) == original)
    }
}
