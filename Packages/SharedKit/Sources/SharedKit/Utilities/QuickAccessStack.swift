import CoreGraphics
import Foundation

/// The pending Quick Access cards, oldest first. The newest card is the top of the pile.
public struct QuickAccessStackState<Card: Identifiable> {
    public private(set) var cards: [Card] = []

    public init() {}

    public var count: Int { cards.count }
    public var isEmpty: Bool { cards.isEmpty }
    public var isStacked: Bool { cards.count > 1 }

    public mutating func add(_ card: Card) {
        guard !contains(card.id) else { return }
        cards.append(card)
    }

    /// Puts an older capture back under the pile, as when one comes back from History.
    public mutating func insertAtBottom(_ card: Card) {
        guard !contains(card.id) else { return }
        cards.insert(card, at: 0)
    }

    /// Removes a card that was closed, acted on or marked processed. Returns whether it was in the stack.
    @discardableResult
    public mutating func remove(id: Card.ID) -> Bool {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return false }
        cards.remove(at: index)
        return true
    }

    /// Evicts the oldest card, which sits at the bottom of the pile.
    public mutating func removeOldest() -> Card? {
        guard !cards.isEmpty else { return nil }
        return cards.removeFirst()
    }

    public mutating func removeAll() -> [Card] {
        let removed = cards
        cards = []
        return removed
    }

    public func contains(_ id: Card.ID) -> Bool {
        cards.contains { $0.id == id }
    }
}

/// How big the Quick Access stack is drawn, and when that changes.
///
/// A new capture shows full size for `fullSizeDwell`, then shrinks to a small tab so it stays out of
/// the way. Resting the pointer on the stack unfurls it; leaving it for `hoverCollapseGrace` shrinks it
/// back to the tab, so crossing the gap between two cards does not collapse the row.
public struct QuickAccessStackPresentation: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        /// Just captured: the full-size pile.
        case fullSize
        /// Parked out of the way: a small sliver of the newest capture.
        case tab
        /// Every card full size in a horizontal row.
        case expanded
    }

    public struct Timing: Equatable, Sendable {
        public var fullSizeDwell: TimeInterval
        /// A pointer passing over the tab on its way elsewhere should not unfurl the row (0.25 s
        /// still opened it by accident), and a press inside this delay drags the tab instead.
        public var hoverExpandDelay: TimeInterval
        public var hoverCollapseGrace: TimeInterval

        public static let standard = Timing(fullSizeDwell: 3, hoverExpandDelay: 0.5, hoverCollapseGrace: 0.75)

        public init(fullSizeDwell: TimeInterval, hoverExpandDelay: TimeInterval, hoverCollapseGrace: TimeInterval) {
            self.fullSizeDwell = fullSizeDwell
            self.hoverExpandDelay = hoverExpandDelay
            self.hoverCollapseGrace = hoverCollapseGrace
        }
    }

    public let timing: Timing
    public private(set) var mode: Mode = .tab
    public private(set) var isPointerInside = false
    public private(set) var shrinkAt: Date?
    public private(set) var expandAt: Date?

    public init(timing: Timing = .standard) {
        self.timing = timing
    }

    /// When `tick(at:)` next has something to do.
    public var nextDeadline: Date? {
        [shrinkAt, expandAt].compactMap { $0 }.min()
    }

    /// A new capture shows full size again, unless the row is already open for it to join.
    public mutating func captureAdded(at now: Date) {
        guard mode != .expanded else { return }
        mode = .fullSize
        shrinkAt = now.addingTimeInterval(timing.fullSizeDwell)
    }

    public mutating func pointerEntered(at now: Date) {
        isPointerInside = true
        if mode == .expanded {
            shrinkAt = nil
        } else if expandAt == nil {
            expandAt = now.addingTimeInterval(timing.hoverExpandDelay)
        }
    }

    public mutating func pointerExited(at now: Date) {
        isPointerInside = false
        expandAt = nil
        guard mode != .tab else { return }
        let graceEnds = now.addingTimeInterval(timing.hoverCollapseGrace)
        shrinkAt = max(shrinkAt ?? graceEnds, graceEnds)
    }

    /// Click, badge or keyboard: open the row, or fold it straight back to the tab.
    public mutating func toggle() {
        expandAt = nil
        shrinkAt = nil
        mode = mode == .expanded ? .tab : .expanded
    }

    /// Pressing the tab before it unfurls drags it rather than opening it.
    public mutating func dragBegan() {
        expandAt = nil
    }

    /// Applies any deadline that has passed. Returns whether the mode changed.
    @discardableResult
    public mutating func tick(at now: Date) -> Bool {
        let previousMode = mode
        if let expandAt, now >= expandAt {
            self.expandAt = nil
            if isPointerInside {
                mode = .expanded
                shrinkAt = nil
            }
        }
        if let shrinkAt, now >= shrinkAt {
            self.shrinkAt = nil
            // Still under the pointer: shrink only once it leaves (pointerExited starts the grace).
            if !isPointerInside { mode = .tab }
        }
        return mode != previousMode
    }

    /// The last card went away; the next capture starts afresh.
    public mutating func reset() {
        self = QuickAccessStackPresentation(timing: timing)
    }
}

/// Where each Quick Access card sits, given where the user parked the pile.
///
/// The newest card always stays at `topCardOrigin`. Collapsed, older cards peek out behind it;
/// expanded, they unfurl in a horizontal row toward whichever side of the screen has more room.
public enum QuickAccessStackLayout {
    /// How far each older card peeks out from behind the one above it.
    public static let pileOffset: CGFloat = 6
    /// Cards deeper than this hide exactly behind the deepest visible one, so a pile of five
    /// still reads as a tidy stack rather than a staircase.
    public static let maxVisiblePileDepth = 2
    public static let expandedSpacing: CGFloat = 12

    /// Frames for every card, oldest first.
    public static func frames(
        cardCount: Int,
        cardSize: CGSize,
        topCardOrigin: CGPoint,
        isExpanded: Bool,
        visibleFrame: CGRect
    ) -> [CGRect] {
        guard cardCount > 0 else { return [] }
        let offsets = isExpanded
            ? expandedOffsets(cardCount: cardCount, cardSize: cardSize, topCardOrigin: topCardOrigin, visibleFrame: visibleFrame)
            : collapsedOffsets(cardCount: cardCount)
        return offsets.map { offset in
            CGRect(
                origin: CGPoint(x: topCardOrigin.x + offset.x, y: topCardOrigin.y + offset.y),
                size: cardSize
            )
        }
    }

    /// Keeps the whole collapsed pile, including the cards peeking out behind the top one, on screen.
    public static func clampedTopCardOrigin(
        _ origin: CGPoint,
        cardSize: CGSize,
        cardCount: Int,
        visibleFrame: CGRect
    ) -> CGPoint {
        let pileExtent = CGFloat(min(max(cardCount - 1, 0), maxVisiblePileDepth)) * pileOffset
        let maxX = visibleFrame.maxX - cardSize.width - pileExtent
        let maxY = visibleFrame.maxY - cardSize.height - pileExtent
        return CGPoint(
            x: max(visibleFrame.minX, min(origin.x, maxX)),
            y: max(visibleFrame.minY, min(origin.y, maxY))
        )
    }

    /// Offsets from the top card, oldest first; depth 0 is the newest card.
    private static func collapsedOffsets(cardCount: Int) -> [CGPoint] {
        (0..<cardCount).map { index in
            let depth = CGFloat(min(cardCount - 1 - index, maxVisiblePileDepth))
            return CGPoint(x: depth * pileOffset, y: depth * pileOffset)
        }
    }

    private static func expandedOffsets(
        cardCount: Int,
        cardSize: CGSize,
        topCardOrigin: CGPoint,
        visibleFrame: CGRect
    ) -> [CGPoint] {
        let roomOnLeft = topCardOrigin.x - visibleFrame.minX
        let roomOnRight = visibleFrame.maxX - (topCardOrigin.x + cardSize.width)
        let direction: CGFloat = roomOnRight >= roomOnLeft ? 1 : -1
        let room = max(roomOnLeft, roomOnRight, 0)
        let fullStep = cardSize.width + expandedSpacing
        let olderCardCount = CGFloat(cardCount - 1)
        // Without room for a full row the cards overlap like a fanned hand instead of leaving the screen.
        let step = olderCardCount > 0 ? min(fullStep, room / olderCardCount) : fullStep
        return (0..<cardCount).map { index in
            let depth = CGFloat(cardCount - 1 - index)
            return CGPoint(x: direction * depth * step, y: 0)
        }
    }
}
