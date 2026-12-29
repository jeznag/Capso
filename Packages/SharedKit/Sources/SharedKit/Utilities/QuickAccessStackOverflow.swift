// Packages/SharedKit/Sources/SharedKit/Utilities/QuickAccessStackOverflow.swift
import Foundation

/// The captures the Quick Access stack pushed off to stay within `maxVisible`, by History entry ID.
///
/// They are still in History. The stack keeps their IDs so it can say how many are waiting, open
/// History on just those, and hand them back as space frees up: the most recently pushed off comes
/// back first, under the cards already there, so the pile always holds the newest unhandled captures.
public struct QuickAccessStackOverflow: Equatable, Sendable {
    /// Previews kept on-screen at once; the oldest is pushed off when a new capture arrives.
    public static let maxVisible = 5

    /// What History says about a pushed-off capture when the stack asks for it back.
    public enum Lookup<Capture> {
        case available(Capture)
        /// Processed, deleted, or its image is no longer on disk: it never comes back.
        case gone
        /// History has not finished saving it yet; it stays queued for a later refill.
        case notYetSaved
    }

    /// What clicking the "+N more" pill opens.
    public enum HistoryRequest: Equatable, Sendable {
        /// The Inbox narrowed to these captures, newest first.
        case focus(entryIDs: [UUID])
        /// Nothing is waiting any more, so plain History.
        case history
    }

    /// Oldest first, so the last element is the next one back onto the pile.
    public private(set) var pushedOffIDs: [UUID] = []

    public init() {}

    public var hiddenCount: Int { pushedOffIDs.count }
    public var hasHiddenCaptures: Bool { !pushedOffIDs.isEmpty }

    public var historyRequest: HistoryRequest {
        hasHiddenCaptures ? .focus(entryIDs: pushedOffIDs.reversed()) : .history
    }

    public static func freeSlots(visibleCount: Int) -> Int {
        max(0, maxVisible - visibleCount)
    }

    public mutating func recordPushedOff(_ entryID: UUID) {
        guard !pushedOffIDs.contains(entryID) else { return }
        pushedOffIDs.append(entryID)
    }

    /// Drops captures that left the Inbox (processed or deleted) while waiting.
    public mutating func forget(_ entryIDs: some Sequence<UUID>) {
        let forgotten = Set(entryIDs)
        pushedOffIDs.removeAll { forgotten.contains($0) }
    }

    /// The capture to put back under the pile: the most recently pushed off one History still has.
    /// Captures History reports gone are dropped on the way; unsaved ones are kept for later.
    public mutating func takeNextRefill<Capture>(
        _ lookup: (UUID) -> Lookup<Capture>
    ) -> (entryID: UUID, capture: Capture)? {
        var index = pushedOffIDs.count - 1
        while index >= 0 {
            let entryID = pushedOffIDs[index]
            switch lookup(entryID) {
            case .available(let capture):
                pushedOffIDs.remove(at: index)
                return (entryID, capture)
            case .gone:
                pushedOffIDs.remove(at: index)
            case .notYetSaved:
                break
            }
            index -= 1
        }
        return nil
    }

    /// Call once the stack is empty: a fresh run of captures starts counting from zero.
    public mutating func reset() {
        pushedOffIDs = []
    }
}

/// Which stack controls a Quick Access card shows, from its place in the pile.
public struct QuickAccessCardChrome: Equatable, Sendable {
    public var stackCount: Int
    public var isTopCard: Bool
    public var mode: QuickAccessStackPresentation.Mode
    public var hiddenCaptureCount: Int

    public init(
        stackCount: Int = 1,
        isTopCard: Bool = true,
        mode: QuickAccessStackPresentation.Mode = .fullSize,
        hiddenCaptureCount: Int = 0
    ) {
        self.stackCount = stackCount
        self.isTopCard = isTopCard
        self.mode = mode
        self.hiddenCaptureCount = hiddenCaptureCount
    }

    public var showsTab: Bool { isTopCard && mode == .tab }
    public var showsStackBadge: Bool { isTopCard && stackCount > 1 && mode == .fullSize }
    public var showsCollapseButton: Bool { isTopCard && mode == .expanded }
    /// On the stack itself in every mode, the parked tab included, so it is seen without opening a card.
    public var showsHiddenCapturesPill: Bool { isTopCard && hiddenCaptureCount > 0 }
}
