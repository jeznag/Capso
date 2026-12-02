import CoreGraphics
import Foundation
import Testing
@testable import SharedKit

private struct Card: Identifiable, Equatable {
    let id: Int
}

@Suite("QuickAccessStackState")
struct QuickAccessStackStateTests {
    @Test("Cards stack oldest first and ignore duplicates")
    func addKeepsCaptureOrder() {
        var stack = QuickAccessStackState<Card>()
        stack.add(Card(id: 1))
        stack.add(Card(id: 2))
        stack.add(Card(id: 1))

        #expect(stack.cards == [Card(id: 1), Card(id: 2)])
        #expect(stack.isStacked)
    }

    @Test("Marking a card processed removes it from the stack")
    func processedCardLeavesTheStack() {
        var stack = QuickAccessStackState<Card>()
        stack.add(Card(id: 1))
        stack.add(Card(id: 2))

        let removed = stack.remove(id: 2)
        let removedAgain = stack.remove(id: 2)

        #expect(removed)
        #expect(!removedAgain)
        #expect(stack.cards == [Card(id: 1)])
        #expect(!stack.isStacked)
    }

    @Test("Eviction removes the oldest card")
    func removeOldestEvictsBottomOfPile() {
        var stack = QuickAccessStackState<Card>()
        (1...3).forEach { stack.add(Card(id: $0)) }

        let evicted = stack.removeOldest()

        #expect(evicted == Card(id: 1))
        #expect(stack.cards == [Card(id: 2), Card(id: 3)])
    }

    @Test("Removing everything empties the stack")
    func removeAllEmptiesStack() {
        var stack = QuickAccessStackState<Card>()
        (1...3).forEach { stack.add(Card(id: $0)) }

        let removed = stack.removeAll()

        #expect(removed.count == 3)
        #expect(stack.isEmpty)
    }
}

@Suite("QuickAccessStackPresentation")
struct QuickAccessStackPresentationTests {
    private let start = Date(timeIntervalSinceReferenceDate: 5_000)
    private let timing = QuickAccessStackPresentation.Timing.standard

    private func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    @Test("Standard timing: 3 s full size, 0.5 s hover delay, 0.75 s grace")
    func standardTiming() {
        #expect(timing.fullSizeDwell == 3)
        #expect(timing.hoverExpandDelay == 0.5)
        #expect(timing.hoverCollapseGrace == 0.75)
    }

    @Test("A capture shows full size for 3 s, then shrinks to the tab")
    func captureDwellsThenShrinks() {
        var presentation = QuickAccessStackPresentation()
        presentation.captureAdded(at: start)

        presentation.tick(at: at(2.9))
        #expect(presentation.mode == .fullSize)

        let changed = presentation.tick(at: at(3))
        #expect(changed)
        #expect(presentation.mode == .tab)
        #expect(presentation.nextDeadline == nil)
    }

    @Test("Another capture restarts the full-size dwell")
    func newCaptureRestartsDwell() {
        var presentation = QuickAccessStackPresentation()
        presentation.captureAdded(at: start)
        presentation.tick(at: at(3))
        presentation.captureAdded(at: at(10))

        #expect(presentation.mode == .fullSize)
        presentation.tick(at: at(12))
        #expect(presentation.mode == .fullSize)
        presentation.tick(at: at(13))
        #expect(presentation.mode == .tab)
    }

    @Test("Resting on the tab unfurls the row after the hover delay")
    func hoverExpandsAfterDelay() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)

        presentation.tick(at: at(0.49))
        #expect(presentation.mode == .tab)
        presentation.tick(at: at(0.5))
        #expect(presentation.mode == .expanded)
    }

    @Test("Leaving before 500 ms cancels, and coming back starts the wait over")
    func earlyExitRestartsHoverWait() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)
        presentation.pointerExited(at: at(0.4))
        presentation.pointerEntered(at: at(0.45))

        presentation.tick(at: at(0.9))
        #expect(presentation.mode == .tab)
        presentation.tick(at: at(0.95))
        #expect(presentation.mode == .expanded)
    }

    @Test("Passing over the tab without resting does not unfurl it")
    func passingOverDoesNotExpand() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)
        presentation.pointerExited(at: at(0.1))

        presentation.tick(at: at(1))
        #expect(presentation.mode == .tab)
        #expect(presentation.nextDeadline == nil)
    }

    @Test("Leaving the row collapses it to the tab after the grace period")
    func leavingCollapsesAfterGrace() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)
        presentation.tick(at: at(0.5))
        presentation.pointerExited(at: at(5))

        presentation.tick(at: at(5.7))
        #expect(presentation.mode == .expanded)
        presentation.tick(at: at(5.75))
        #expect(presentation.mode == .tab)
    }

    @Test("Moving between cards inside the grace period keeps the row open")
    func crossingGapKeepsRowOpen() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)
        presentation.tick(at: at(0.5))
        presentation.pointerExited(at: at(5))
        presentation.pointerEntered(at: at(5.2))

        presentation.tick(at: at(10))
        #expect(presentation.mode == .expanded)
        #expect(presentation.nextDeadline == nil)
    }

    @Test("Hovering a just-captured stack unfurls it and keeps it open past the dwell")
    func hoverDuringDwellExpands() {
        var presentation = QuickAccessStackPresentation()
        presentation.captureAdded(at: start)
        presentation.pointerEntered(at: at(1))
        presentation.tick(at: at(1.5))
        #expect(presentation.mode == .expanded)

        presentation.tick(at: at(4))
        #expect(presentation.mode == .expanded)
    }

    @Test("A capture while the row is open joins the row")
    func captureJoinsOpenRow() {
        var presentation = QuickAccessStackPresentation()
        presentation.toggle()
        presentation.captureAdded(at: start)

        #expect(presentation.mode == .expanded)
    }

    @Test("Click toggles between the row and the tab without timers")
    func toggleOpensAndCloses() {
        var presentation = QuickAccessStackPresentation()
        presentation.captureAdded(at: start)

        presentation.toggle()
        #expect(presentation.mode == .expanded)
        #expect(presentation.nextDeadline == nil)
        presentation.toggle()
        #expect(presentation.mode == .tab)
    }

    @Test("Pressing the tab before it unfurls drags it instead of opening it")
    func dragCancelsPendingExpand() {
        var presentation = QuickAccessStackPresentation()
        presentation.pointerEntered(at: start)
        presentation.dragBegan()

        presentation.tick(at: at(1))
        #expect(presentation.mode == .tab)
    }

    @Test("Reset returns to the tab with no pending deadlines")
    func resetClearsState() {
        var presentation = QuickAccessStackPresentation()
        presentation.captureAdded(at: start)
        presentation.pointerEntered(at: start)
        presentation.reset()

        #expect(presentation == QuickAccessStackPresentation())
    }
}

@Suite("QuickAccessStackLayout")
struct QuickAccessStackLayoutTests {
    private let visibleFrame = CGRect(x: 0, y: 40, width: 1440, height: 860)
    private let cardSize = CGSize(width: 288, height: 200)

    @Test("A collapsed pile keeps the newest card at the origin with older cards peeking out behind")
    func collapsedPilePeeksOut() {
        let origin = CGPoint(x: 100, y: 100)
        let frames = QuickAccessStackLayout.frames(
            cardCount: 4,
            cardSize: cardSize,
            topCardOrigin: origin,
            isExpanded: false,
            visibleFrame: visibleFrame
        )

        #expect(frames.last?.origin == origin)
        #expect(frames[2].origin == CGPoint(x: 106, y: 106))
        // Deeper cards hide behind the deepest visible one.
        #expect(frames[0].origin == CGPoint(x: 112, y: 112))
        #expect(frames[1].origin == CGPoint(x: 112, y: 112))
    }

    @Test("Expanding near the left edge unfurls the row to the right")
    func expandsRightFromLeftEdge() {
        let origin = CGPoint(x: 16, y: 56)
        let frames = QuickAccessStackLayout.frames(
            cardCount: 3,
            cardSize: cardSize,
            topCardOrigin: origin,
            isExpanded: true,
            visibleFrame: visibleFrame
        )

        #expect(frames.map(\.minY).allSatisfy { $0 == origin.y })
        #expect(frames[2].origin == origin)
        #expect(frames[1].minX == origin.x + cardSize.width + QuickAccessStackLayout.expandedSpacing)
        #expect(frames[0].minX == origin.x + 2 * (cardSize.width + QuickAccessStackLayout.expandedSpacing))
    }

    @Test("Expanding near the right edge unfurls the row to the left")
    func expandsLeftFromRightEdge() {
        let origin = CGPoint(x: visibleFrame.maxX - cardSize.width - 16, y: 56)
        let frames = QuickAccessStackLayout.frames(
            cardCount: 2,
            cardSize: cardSize,
            topCardOrigin: origin,
            isExpanded: true,
            visibleFrame: visibleFrame
        )

        #expect(frames[1].origin == origin)
        #expect(frames[0].maxX < origin.x)
    }

    @Test("A row too wide for the screen overlaps its cards instead of leaving the screen")
    func crowdedRowStaysOnScreen() {
        let narrowFrame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let origin = CGPoint(x: 0, y: 0)
        let frames = QuickAccessStackLayout.frames(
            cardCount: 5,
            cardSize: cardSize,
            topCardOrigin: origin,
            isExpanded: true,
            visibleFrame: narrowFrame
        )

        #expect(frames.allSatisfy { $0.maxX <= narrowFrame.maxX })
        #expect(frames[0].maxX == narrowFrame.maxX)
    }

    @Test("A pile dragged past the screen edge is pulled back fully on screen")
    func clampKeepsPileOnScreen() {
        let clamped = QuickAccessStackLayout.clampedTopCardOrigin(
            CGPoint(x: 1400, y: -50),
            cardSize: cardSize,
            cardCount: 3,
            visibleFrame: visibleFrame
        )

        let pileExtent = CGFloat(QuickAccessStackLayout.maxVisiblePileDepth) * QuickAccessStackLayout.pileOffset
        #expect(clamped.x == visibleFrame.maxX - cardSize.width - pileExtent)
        #expect(clamped.y == visibleFrame.minY)
    }

    @Test("A pile already on screen is left where the user put it")
    func clampLeavesOnScreenPileAlone() {
        let origin = CGPoint(x: 600, y: 300)
        let clamped = QuickAccessStackLayout.clampedTopCardOrigin(
            origin,
            cardSize: cardSize,
            cardCount: 5,
            visibleFrame: visibleFrame
        )

        #expect(clamped == origin)
    }
}

@Suite("HoldToConfirm")
struct HoldToConfirmTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test("Marking processed needs a 0.7 second hold")
    func markProcessedDuration() {
        #expect(HoldToConfirm().requiredDuration == 0.7)
    }

    @Test("Releasing early cancels")
    func earlyReleaseCancels() {
        var hold = HoldToConfirm()
        hold.press(at: start)

        #expect(abs(hold.progress(at: start.addingTimeInterval(0.35)) - 0.5) < 0.0001)
        let confirmed = hold.release(at: start.addingTimeInterval(0.69))

        #expect(!confirmed)
        #expect(!hold.isPressing)
    }

    @Test("Holding for the full duration confirms")
    func fullHoldConfirms() {
        var hold = HoldToConfirm()
        hold.press(at: start)

        #expect(hold.isComplete(at: start.addingTimeInterval(0.7)))
        let confirmed = hold.release(at: start.addingTimeInterval(0.8))
        #expect(confirmed)
    }

    @Test("Key repeat does not restart the hold")
    func repeatedPressKeepsOriginalStart() {
        var hold = HoldToConfirm()
        hold.press(at: start)
        hold.press(at: start.addingTimeInterval(0.5))

        #expect(hold.isComplete(at: start.addingTimeInterval(0.7)))
    }

    @Test("Progress is zero when not pressing and capped at one")
    func progressBounds() {
        var hold = HoldToConfirm()
        #expect(hold.progress(at: start) == 0)
        #expect(!hold.isComplete(at: start))

        hold.press(at: start)
        #expect(hold.progress(at: start.addingTimeInterval(10)) == 1)

        hold.cancel()
        #expect(hold.progress(at: start.addingTimeInterval(10)) == 0)
    }

    @Test("Assistive technology confirms with a second activation inside the window")
    func repeatToConfirm() {
        var confirmation = RepeatToConfirm()

        let first = confirmation.activate(at: start)
        let second = confirmation.activate(at: start.addingTimeInterval(2))
        // The confirmation consumed the arming, so the next activation arms again.
        let third = confirmation.activate(at: start.addingTimeInterval(3))

        #expect(!first)
        #expect(second)
        #expect(!third)
    }

    @Test("A second activation after the window only re-arms")
    func lateRepeatReArms() {
        var confirmation = RepeatToConfirm()

        let first = confirmation.activate(at: start)
        let late = confirmation.activate(at: start.addingTimeInterval(6))
        let confirmed = confirmation.activate(at: start.addingTimeInterval(7))

        #expect(!first)
        #expect(!late)
        #expect(confirmed)
    }
}

@Suite("AppSettings Quick Access stack origin")
struct QuickAccessStackOriginSettingsTests {
    @Test("The dragged stack origin persists and can be cleared")
    func stackOriginPersists() {
        let suite = "test.quickAccessStackOrigin"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.quickAccessStackOrigin == nil)

        settings.quickAccessStackOrigin = CGPoint(x: 320.5, y: 48)
        #expect(AppSettings(defaults: defaults).quickAccessStackOrigin == CGPoint(x: 320.5, y: 48))

        settings.quickAccessStackOrigin = nil
        #expect(AppSettings(defaults: defaults).quickAccessStackOrigin == nil)
    }
}

@Suite("QuickAccessQuickLookLayout")
struct QuickAccessQuickLookLayoutTests {
    private let visibleFrame = CGRect(x: 0, y: 25, width: 1600, height: 875)

    @Test("The preview fills 80% of the screen along its limiting side, centred")
    func previewFitsEightyPercentCentred() {
        let frame = QuickAccessQuickLookLayout.frame(
            imagePixelSize: CGSize(width: 3200, height: 1000),
            visibleFrame: visibleFrame
        )

        #expect(frame.width == 1280)
        #expect(frame.height == 400)
        #expect(abs(frame.midX - visibleFrame.midX) <= 1)
        #expect(abs(frame.midY - visibleFrame.midY) <= 1)
    }

    @Test("A tall screenshot is limited by the screen height")
    func tallScreenshotFitsHeight() {
        let frame = QuickAccessQuickLookLayout.frame(
            imagePixelSize: CGSize(width: 500, height: 2000),
            visibleFrame: visibleFrame
        )

        #expect(frame.height == 700)
        #expect(frame.width == 175)
    }

    @Test("Arrow keys move between cards and stop at either end")
    func arrowNavigationClamps() {
        #expect(QuickAccessQuickLookLayout.index(movingFrom: 1, by: 1, count: 3) == 2)
        #expect(QuickAccessQuickLookLayout.index(movingFrom: 2, by: 1, count: 3) == 2)
        #expect(QuickAccessQuickLookLayout.index(movingFrom: 0, by: -1, count: 3) == 0)
        #expect(QuickAccessQuickLookLayout.index(movingFrom: 0, by: 1, count: 0) == 0)
    }
}
