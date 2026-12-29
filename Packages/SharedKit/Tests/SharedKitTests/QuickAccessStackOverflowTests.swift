import Foundation
import Testing
@testable import SharedKit

@Suite("QuickAccessStackOverflow")
struct QuickAccessStackOverflowTests {
    @Test("A new stack has no hidden captures")
    func startsEmpty() {
        let overflow = QuickAccessStackOverflow()
        #expect(overflow.hiddenCount == 0)
        #expect(!overflow.hasHiddenCaptures)
        #expect(overflow.historyRequest == .history)
    }

    @Test("Every capture pushed off the stack is counted once")
    func countsPushedOffCaptures() {
        var overflow = QuickAccessStackOverflow()
        let ids = (0..<18).map { _ in UUID() }
        ids.forEach { overflow.recordPushedOff($0) }
        overflow.recordPushedOff(ids[0])
        #expect(overflow.hiddenCount == 18)
        #expect(overflow.hasHiddenCaptures)
    }

    @Test("Resetting starts the count over")
    func resetClearsCount() {
        var overflow = QuickAccessStackOverflow()
        overflow.recordPushedOff(UUID())
        overflow.reset()
        #expect(overflow == QuickAccessStackOverflow())
    }

    @Test("Refill hands back the most recently pushed-off capture first")
    func refillsNewestPushedOffFirst() {
        var overflow = QuickAccessStackOverflow()
        let ids = (0..<3).map { _ in UUID() }
        ids.forEach { overflow.recordPushedOff($0) }

        let taken = (0..<3).compactMap { _ in overflow.takeNextRefill { .available($0) }?.entryID }

        #expect(taken == ids.reversed())
        #expect(overflow.hiddenCount == 0)
        #expect(overflow.takeNextRefill { QuickAccessStackOverflow.Lookup.available($0) } == nil)
    }

    @Test("A refill lowers the count by one")
    func countDropsAfterRefill() {
        var overflow = QuickAccessStackOverflow()
        (0..<4).forEach { _ in overflow.recordPushedOff(UUID()) }

        _ = overflow.takeNextRefill { .available($0) }

        #expect(overflow.hiddenCount == 3)
    }

    @Test("Processed or missing captures are dropped, never refilled")
    func skipsGoneCaptures() {
        var overflow = QuickAccessStackOverflow()
        let older = UUID(), processed = UUID(), missingFile = UUID()
        [older, processed, missingFile].forEach { overflow.recordPushedOff($0) }
        let gone: Set<UUID> = [processed, missingFile]

        let next = overflow.takeNextRefill { id in
            gone.contains(id) ? .gone : .available(id)
        }

        #expect(next?.entryID == older)
        #expect(overflow.hiddenCount == 0, "Gone captures no longer count as waiting")
    }

    @Test("A capture History is still saving stays queued for the next refill")
    func keepsUnsavedCaptures() {
        var overflow = QuickAccessStackOverflow()
        let saved = UUID(), saving = UUID()
        [saved, saving].forEach { overflow.recordPushedOff($0) }

        let next = overflow.takeNextRefill { id in
            id == saving ? .notYetSaved : .available(id)
        }

        #expect(next?.entryID == saved)
        #expect(overflow.pushedOffIDs == [saving])
    }

    @Test("Captures processed elsewhere stop counting")
    func forgetsProcessedCaptures() {
        var overflow = QuickAccessStackOverflow()
        let ids = (0..<3).map { _ in UUID() }
        ids.forEach { overflow.recordPushedOff($0) }

        overflow.forget([ids[1]])

        #expect(overflow.pushedOffIDs == [ids[0], ids[2]])
    }

    @Test("The pill opens History on the waiting captures, newest first")
    func historyRequestFocusesWaitingCaptures() {
        var overflow = QuickAccessStackOverflow()
        let ids = (0..<3).map { _ in UUID() }
        ids.forEach { overflow.recordPushedOff($0) }

        #expect(overflow.historyRequest == .focus(entryIDs: ids.reversed()))
    }

    @Test("Free slots never go negative")
    func freeSlots() {
        #expect(QuickAccessStackOverflow.freeSlots(visibleCount: 0) == QuickAccessStackOverflow.maxVisible)
        #expect(QuickAccessStackOverflow.freeSlots(visibleCount: 4) == 1)
        #expect(QuickAccessStackOverflow.freeSlots(visibleCount: 9) == 0)
    }
}

/// Drives `QuickAccessStackState` and `QuickAccessStackOverflow` the way `CaptureCoordinator` and
/// `QuickAccessStackController` do, against an in-memory History.
@Suite("Quick Access stack refill")
struct QuickAccessStackRefillTests {
    private struct Card: Identifiable, Equatable {
        let entryID: UUID
        var id: UUID { entryID }
    }

    private struct Pile {
        var state = QuickAccessStackState<Card>()
        var overflow = QuickAccessStackOverflow()
        var processed: Set<UUID> = []
        var deletedFromDisk: Set<UUID> = []

        var entryIDs: [UUID] { state.cards.map(\.entryID) }

        mutating func capture() -> UUID {
            let id = UUID()
            while state.count >= QuickAccessStackOverflow.maxVisible, let oldest = state.removeOldest() {
                overflow.recordPushedOff(oldest.entryID)
            }
            state.add(Card(entryID: id))
            return id
        }

        /// Copy, hold-to-process and a drop all mark the capture processed before it leaves.
        mutating func copy(_ id: UUID) {
            processed.insert(id)
            leave(id)
        }

        mutating func leave(_ id: UUID) {
            state.remove(id: id)
            refill()
            if state.isEmpty { overflow.reset() }
        }

        mutating func refill() {
            let processed = processed, deletedFromDisk = deletedFromDisk
            while QuickAccessStackOverflow.freeSlots(visibleCount: state.count) > 0,
                  let next = overflow.takeNextRefill({ id -> QuickAccessStackOverflow.Lookup<Card> in
                      processed.contains(id) || deletedFromDisk.contains(id) ? .gone : .available(Card(entryID: id))
                  }) {
                state.insertAtBottom(next.capture)
            }
        }
    }

    @Test("Processing one of a full stack brings back the next capture from History, underneath")
    func refillKeepsChronologicalOrder() {
        var pile = Pile()
        let captures = (0..<7).map { _ in pile.capture() }
        #expect(pile.entryIDs == Array(captures[2...]))
        #expect(pile.overflow.hiddenCount == 2)

        pile.leave(captures[6])

        #expect(pile.entryIDs == Array(captures[1...5]), "Oldest first: the refilled capture sits at the bottom")
        #expect(pile.state.count == QuickAccessStackOverflow.maxVisible)
        #expect(pile.overflow.hiddenCount == 1)
    }

    @Test("Copying a capture processes it and refills the stack")
    func copyProcessesAndRefills() {
        var pile = Pile()
        let captures = (0..<6).map { _ in pile.capture() }

        pile.copy(captures[3])

        #expect(pile.processed == [captures[3]])
        #expect(!pile.entryIDs.contains(captures[3]))
        #expect(pile.entryIDs.first == captures[0])
        #expect(pile.overflow.hiddenCount == 0)
    }

    @Test("Refill skips captures processed or deleted while they waited")
    func refillSkipsHandledCaptures() {
        var pile = Pile()
        let captures = (0..<8).map { _ in pile.capture() }
        pile.processed.insert(captures[2])
        pile.deletedFromDisk.insert(captures[1])

        pile.leave(captures[7])

        #expect(pile.entryIDs == [captures[0]] + Array(captures[3...6]))
        #expect(pile.overflow.hiddenCount == 0)
    }

    @Test("The stack never grows past its limit")
    func neverOverfills() {
        var pile = Pile()
        let captures = (0..<12).map { _ in pile.capture() }

        pile.leave(captures[11])
        pile.leave(captures[10])

        #expect(pile.state.count == QuickAccessStackOverflow.maxVisible)
        #expect(pile.overflow.hiddenCount == 5)
    }
}

@Suite("QuickAccessCardChrome")
struct QuickAccessCardChromeTests {
    @Test("The pill shows on the parked tab too, not only on an opened card",
          arguments: [QuickAccessStackPresentation.Mode.tab, .fullSize, .expanded])
    func pillShowsInEveryMode(mode: QuickAccessStackPresentation.Mode) {
        let chrome = QuickAccessCardChrome(stackCount: 5, isTopCard: true, mode: mode, hiddenCaptureCount: 2)
        #expect(chrome.showsHiddenCapturesPill)
    }

    @Test("Only the top card carries the pill, and only while captures are waiting")
    func pillNeedsTopCardAndWaitingCaptures() {
        #expect(!QuickAccessCardChrome(stackCount: 5, isTopCard: false, mode: .tab, hiddenCaptureCount: 2).showsHiddenCapturesPill)
        #expect(!QuickAccessCardChrome(stackCount: 5, isTopCard: true, mode: .tab, hiddenCaptureCount: 0).showsHiddenCapturesPill)
    }

    @Test("Stack controls follow the mode")
    func stackControls() {
        #expect(QuickAccessCardChrome(stackCount: 3, mode: .tab).showsTab)
        #expect(QuickAccessCardChrome(stackCount: 3, mode: .fullSize).showsStackBadge)
        #expect(!QuickAccessCardChrome(stackCount: 1, mode: .fullSize).showsStackBadge)
        #expect(QuickAccessCardChrome(stackCount: 3, mode: .expanded).showsCollapseButton)
    }
}
