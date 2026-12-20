//
//  Layout.swift
//  IcyCore
//

import Foundation

/// The items in each section, each list ordered left to right as they
/// appear in the menu bar. Control items are not included.
public struct Arrangement: Equatable, Sendable {
    public var sections: [SectionName: [ItemTag]]

    public init(sections: [SectionName: [ItemTag]] = [:]) {
        self.sections = sections
    }

    public subscript(section: SectionName) -> [ItemTag] {
        get { sections[section, default: []] }
        set { sections[section] = newValue }
    }

    /// All items, left to right across the whole menu bar.
    public var allItems: [ItemTag] {
        self[.alwaysHidden] + self[.hidden] + self[.visible]
    }

    /// The section that contains the item, if any.
    public func section(of tag: ItemTag) -> SectionName? {
        SectionName.allCases.first { self[$0].contains(tag) }
    }

    /// A missing section and an empty section are the same thing.
    public static func == (lhs: Arrangement, rhs: Arrangement) -> Bool {
        SectionName.allCases.allSatisfy { lhs[$0] == rhs[$0] }
    }
}

/// A layout remembered across relaunches and reboots (MB-14).
public struct SavedLayout: Codable, Equatable, Sendable {
    /// Ordered item keys per section, left to right.
    public var sections: [SectionName: [ItemTag]]

    public init(sections: [SectionName: [ItemTag]] = [:]) {
        self.sections = sections
    }

    public subscript(section: SectionName) -> [ItemTag] {
        get { sections[section, default: []] }
        set { sections[section] = newValue }
    }

    public var isEmpty: Bool {
        sections.values.allSatisfy(\.isEmpty)
    }

    public func section(of tag: ItemTag) -> SectionName? {
        SectionName.allCases.first { self[$0].contains(tag) }
    }

    public func contains(_ tag: ItemTag) -> Bool {
        section(of: tag) != nil
    }

    // Encode sections keyed by raw value so the JSON stays readable.
    private enum CodingKeys: String, CodingKey { case sections }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent([String: [ItemTag]].self, forKey: .sections) ?? [:]
        sections = raw.reduce(into: [:]) { result, pair in
            if let name = SectionName(rawValue: pair.key) {
                result[name] = pair.value
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        let raw = sections.reduce(into: [String: [ItemTag]]()) { $0[$1.key.rawValue] = $1.value }
        try c.encode(raw, forKey: .sections)
    }

    /// Records the current arrangement while keeping the saved places of
    /// items whose apps aren't running right now.
    public func merging(_ arrangement: Arrangement) -> SavedLayout {
        let present = Set(arrangement.allItems)
        var result = SavedLayout()
        for section in SectionName.allCases {
            var list = arrangement[section].filter { !$0.isEphemeral }
            let old = self[section]
            for (index, tag) in old.enumerated() where !present.contains(tag) && !list.contains(tag) {
                // Insert after the nearest saved left neighbor that is
                // still in the list, or at the start.
                let leftNeighbors = old[..<index].reversed()
                if let anchor = leftNeighbors.first(where: { list.contains($0) }),
                   let anchorIndex = list.firstIndex(of: anchor) {
                    list.insert(tag, at: anchorIndex + 1)
                } else {
                    list.insert(tag, at: 0)
                }
            }
            result[section] = list
        }
        return result
    }
}

/// A position in the menu bar that an item can be moved next to.
public enum MoveAnchor: Hashable, Sendable, CustomStringConvertible {
    /// Another menu bar item.
    case item(ItemTag)
    /// The divider that starts the given section on its right side
    /// (``SectionName/hidden`` or ``SectionName/alwaysHidden``).
    case divider(SectionName)

    public var description: String {
        switch self {
        case .item(let tag): tag.description
        case .divider(let section): "\(section.rawValue) divider"
        }
    }
}

/// Where to move an item relative to an anchor.
public enum MoveTarget: Hashable, Sendable, CustomStringConvertible {
    case leftOf(MoveAnchor)
    case rightOf(MoveAnchor)

    public var anchor: MoveAnchor {
        switch self {
        case .leftOf(let anchor), .rightOf(let anchor): anchor
        }
    }

    public var description: String {
        switch self {
        case .leftOf(let anchor): "left of \(anchor)"
        case .rightOf(let anchor): "right of \(anchor)"
        }
    }
}

/// A single move in a plan.
public struct PlannedMove: Hashable, Sendable {
    public var item: ItemTag
    public var target: MoveTarget

    public init(item: ItemTag, target: MoveTarget) {
        self.item = item
        self.target = target
    }
}

/// Computes target arrangements and the moves needed to reach them.
public enum LayoutPlanner {
    private enum Token: Hashable {
        case item(ItemTag)
        case divider(SectionName)

        var anchor: MoveAnchor {
            switch self {
            case .item(let tag): .item(tag)
            case .divider(let section): .divider(section)
            }
        }
    }

    /// Flattens an arrangement into one left-to-right token list.
    private static func tokens(for arrangement: Arrangement, alwaysHiddenEnabled: Bool) -> [Token] {
        var result = [Token]()
        if alwaysHiddenEnabled {
            result += arrangement[.alwaysHidden].map(Token.item)
            result.append(.divider(.alwaysHidden))
        }
        result += arrangement[.hidden].map(Token.item)
        result.append(.divider(.hidden))
        result += arrangement[.visible].map(Token.item)
        return result
    }

    /// Returns the arrangement Icy should restore.
    ///
    /// - Parameters:
    ///   - current: The arrangement in the menu bar right now.
    ///   - saved: The remembered layout.
    ///   - restoring: Items to put back in their saved places. Every other
    ///     item keeps its current section and order. On launch this is
    ///     every item; afterwards it is only items that macOS re-added.
    ///   - alwaysHiddenEnabled: Whether the always-hidden section exists.
    ///     When it doesn't, saved always-hidden items go to hidden.
    public static func targetArrangement(
        current: Arrangement,
        saved: SavedLayout,
        restoring: Set<ItemTag>,
        alwaysHiddenEnabled: Bool
    ) -> Arrangement {
        func effective(_ section: SectionName) -> SectionName {
            section == .alwaysHidden && !alwaysHiddenEnabled ? .hidden : section
        }

        let restorable = restoring.filter { saved.contains($0) && $0.isMovable }
        var result = Arrangement()

        // Items that keep their current place.
        for section in SectionName.allCases {
            let kept = current[section].filter { !restorable.contains($0) }
            result[effective(section)] += kept
        }

        // Insert restored items next to their saved neighbors.
        for section in SectionName.allCases {
            let savedList = saved[section]
            let destination = effective(section)
            for (index, tag) in savedList.enumerated() where restorable.contains(tag) {
                guard current.section(of: tag) != nil else { continue }
                var list = result[destination]
                if let right = savedList[(index + 1)...].first(where: { list.contains($0) }),
                   let rightIndex = list.firstIndex(of: right) {
                    list.insert(tag, at: rightIndex)
                } else if let left = savedList[..<index].reversed().first(where: { list.contains($0) }),
                          let leftIndex = list.firstIndex(of: left) {
                    list.insert(tag, at: leftIndex + 1)
                } else if destination == .visible {
                    // Nothing saved nearby: start of the visible section,
                    // next to the hidden divider.
                    list.insert(tag, at: 0)
                } else {
                    // End of a hidden section, next to its divider.
                    list.append(tag)
                }
                result[destination] = list
            }
        }

        // Privacy indicators can never be hidden.
        for section in [SectionName.hidden, .alwaysHidden] {
            let forced = result[section].filter { !$0.canBeHidden }
            if !forced.isEmpty {
                result[section].removeAll { !$0.canBeHidden }
                result[.visible] = forced + result[.visible]
            }
        }
        return result
    }

    /// Returns the moves that turn `current` into `target`.
    ///
    /// Works right to left: once an item's right neighbor matches the
    /// target, everything right of it is final, so each item moves at
    /// most once and items already in place don't move at all.
    public static func moves(
        from current: Arrangement,
        to target: Arrangement,
        alwaysHiddenEnabled: Bool
    ) -> [PlannedMove] {
        var sequence = tokens(for: current, alwaysHiddenEnabled: alwaysHiddenEnabled)
        let goal = tokens(for: target, alwaysHiddenEnabled: alwaysHiddenEnabled)
        let present = Set(sequence)
        var plan = [PlannedMove]()
        var rightNeighbor: Token?

        for token in goal.reversed() {
            guard present.contains(token), let index = sequence.firstIndex(of: token) else {
                continue
            }
            defer { rightNeighbor = token }

            guard case .item(let tag) = token, tag.isMovable else {
                // Dividers and immovable items are fixed points.
                continue
            }

            let currentRight: Token? = index + 1 < sequence.count ? sequence[index + 1] : nil
            if currentRight == rightNeighbor {
                continue
            }

            sequence.remove(at: index)
            let move: PlannedMove
            if let rightNeighbor, let anchorIndex = sequence.firstIndex(of: rightNeighbor) {
                sequence.insert(token, at: anchorIndex)
                move = PlannedMove(item: tag, target: .leftOf(rightNeighbor.anchor))
            } else if let last = sequence.last {
                sequence.append(token)
                move = PlannedMove(item: tag, target: .rightOf(last.anchor))
            } else {
                sequence.insert(token, at: index)
                continue
            }
            plan.append(move)
        }
        return plan
    }

    /// Applies one move to an arrangement, the way the menu bar would.
    /// Used by the layout editor for optimistic updates and by tests.
    public static func apply(
        _ move: PlannedMove,
        to arrangement: Arrangement,
        alwaysHiddenEnabled: Bool
    ) -> Arrangement {
        var sequence = tokens(for: arrangement, alwaysHiddenEnabled: alwaysHiddenEnabled)
        guard let index = sequence.firstIndex(of: .item(move.item)) else {
            return arrangement
        }
        let token = sequence.remove(at: index)
        let anchorToken: Token = switch move.target.anchor {
        case .item(let tag): .item(tag)
        case .divider(let section): .divider(section)
        }
        guard let anchorIndex = sequence.firstIndex(of: anchorToken) else {
            return arrangement
        }
        switch move.target {
        case .leftOf: sequence.insert(token, at: anchorIndex)
        case .rightOf: sequence.insert(token, at: anchorIndex + 1)
        }
        return makeArrangement(from: sequence, alwaysHiddenEnabled: alwaysHiddenEnabled)
    }

    private static func makeArrangement(from sequence: [Token], alwaysHiddenEnabled: Bool) -> Arrangement {
        var result = Arrangement()
        var section: SectionName = alwaysHiddenEnabled ? .alwaysHidden : .hidden
        for token in sequence {
            switch token {
            case .item(let tag):
                result[section].append(tag)
            case .divider(.alwaysHidden):
                section = .hidden
            case .divider:
                section = .visible
            }
        }
        return result
    }

    /// The move that places an item at an index in a section, as the
    /// layout editor requests it. Index is in the section's list as it
    /// would be after removing the item.
    public static func move(
        _ tag: ItemTag,
        toSection section: SectionName,
        index: Int,
        in arrangement: Arrangement
    ) -> PlannedMove {
        let list = arrangement[section].filter { $0 != tag }
        let index = index.clamped(to: 0...list.count)
        if index < list.count {
            return PlannedMove(item: tag, target: .leftOf(.item(list[index])))
        }
        if let last = list.last {
            return PlannedMove(item: tag, target: .rightOf(.item(last)))
        }
        // Empty section: place next to the section's divider.
        switch section {
        case .visible:
            return PlannedMove(item: tag, target: .rightOf(.divider(.hidden)))
        case .hidden:
            return PlannedMove(item: tag, target: .leftOf(.divider(.hidden)))
        case .alwaysHidden:
            return PlannedMove(item: tag, target: .leftOf(.divider(.alwaysHidden)))
        }
    }
}
