import CoreGraphics

/// The pending Quick Access cards, oldest first, and whether the pile is fanned out.
///
/// The newest card is the top of the pile. A pile of one card has nothing to fan out,
/// so the stack collapses itself whenever it drops back to a single card.
public struct QuickAccessStackState<Card: Identifiable> {
    public private(set) var cards: [Card] = []
    public private(set) var isExpanded = false

    public init() {}

    public var count: Int { cards.count }
    public var isEmpty: Bool { cards.isEmpty }
    public var isStacked: Bool { cards.count > 1 }

    public mutating func add(_ card: Card) {
        guard !contains(card.id) else { return }
        cards.append(card)
    }

    /// Removes a card that was closed, acted on or marked processed. Returns whether it was in the stack.
    @discardableResult
    public mutating func remove(id: Card.ID) -> Bool {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return false }
        cards.remove(at: index)
        collapseUnlessStacked()
        return true
    }

    /// Evicts the oldest card, which sits at the bottom of the pile.
    public mutating func removeOldest() -> Card? {
        guard !cards.isEmpty else { return nil }
        let oldest = cards.removeFirst()
        collapseUnlessStacked()
        return oldest
    }

    public mutating func removeAll() -> [Card] {
        let removed = cards
        cards = []
        isExpanded = false
        return removed
    }

    public mutating func toggleExpanded() {
        isExpanded = isStacked && !isExpanded
    }

    public mutating func collapse() {
        isExpanded = false
    }

    public func contains(_ id: Card.ID) -> Bool {
        cards.contains { $0.id == id }
    }

    private mutating func collapseUnlessStacked() {
        if !isStacked { isExpanded = false }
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
