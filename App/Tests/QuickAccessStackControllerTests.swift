import AppKit
import CaptureKit
import SharedKit
import XCTest
@testable import Capso

@MainActor
final class QuickAccessStackControllerTests: XCTestCase {
    private var suiteName = ""
    private var settings: AppSettings!

    override func setUpWithError() throws {
        suiteName = "QuickAccessStackControllerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        settings = AppSettings(defaults: defaults)
        settings.quickAccessAutoClose = false
        settings.quickAccessPosition = .bottomLeft
        settings.historyEnabled = true
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    /// Short timings so the dwell, hover delay and grace elapse quickly in tests.
    private let fastTiming = QuickAccessStackPresentation.Timing(
        fullSizeDwell: 0.6,
        hoverExpandDelay: 0.1,
        hoverCollapseGrace: 0.3
    )

    func testNewCaptureShowsFullSizePileThenShrinksToTab() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let windows = try (0..<3).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 0.4)

        let newest = try XCTUnwrap(windows.last)
        XCTAssertEqual(stack.mode, .fullSize)
        XCTAssertEqual(newest.frame.size, QuickAccessWindow.cardSize)
        XCTAssertTrue(windows.dropLast().allSatisfy { $0.frame.minX > newest.frame.minX && $0.frame.minY > newest.frame.minY })
        XCTAssertTrue(newest.stackRole.showsStackBadge)

        settleRunLoop(for: 0.8)

        XCTAssertEqual(stack.mode, .tab)
        XCTAssertEqual(newest.frame.size, QuickAccessWindow.tabSize)
        XCTAssertTrue(newest.stackRole.showsTab)
        XCTAssertFalse(windows[0].stackRole.showsTab)
        XCTAssertEqual(newest.stackRole.stackCount, 3)
    }

    func testHoveringTheTabUnfurlsARowAndLeavingTucksItAway() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let windows = try (0..<3).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 1.2)
        let newest = try XCTUnwrap(windows.last)
        XCTAssertEqual(stack.mode, .tab)

        stack.hoverChanged(newest, isHovering: true)
        settleRunLoop(for: 0.5)

        XCTAssertEqual(stack.mode, .expanded)
        XCTAssertEqual(Set(windows.map(\.frame.minY)).count, 1, "An expanded stack is one horizontal row")
        XCTAssertEqual(Set(windows.map(\.frame.minX)).count, 3)
        XCTAssertTrue(windows.allSatisfy { $0.frame.size == QuickAccessWindow.cardSize })
        XCTAssertTrue(newest.stackRole.showsCollapseButton)

        // Crossing to the next card inside the grace period keeps the row open.
        stack.hoverChanged(newest, isHovering: false)
        stack.hoverChanged(windows[1], isHovering: true)
        settleRunLoop(for: 0.5)
        XCTAssertEqual(stack.mode, .expanded)

        stack.hoverChanged(windows[1], isHovering: false)
        settleRunLoop(for: 0.6)
        XCTAssertEqual(stack.mode, .tab)
        XCTAssertEqual(newest.frame.size, QuickAccessWindow.tabSize)
    }

    func testClickTogglesBetweenRowAndTab() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let windows = try (0..<2).map { _ in try makeWindow() }
        windows.forEach(stack.add)

        stack.toggleExpanded()
        settleRunLoop(for: 0.4)
        XCTAssertEqual(stack.mode, .expanded)

        stack.toggleExpanded()
        settleRunLoop(for: 0.4)
        XCTAssertEqual(stack.mode, .tab)
        XCTAssertEqual(try XCTUnwrap(windows.last).frame.size, QuickAccessWindow.tabSize)
    }

    func testDraggingMovesTheWholePileAndRemembersWhereItWasParked() throws {
        // Standard timing keeps the full-size pile up for the whole drag.
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<2).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 0.4)
        let before = windows.map(\.frame.origin)
        let translation = CGSize(width: 120, height: 80)

        stack.handleDrag(.moved(translation: translation))
        stack.handleDrag(.ended)
        settleRunLoop(for: 0.4)

        for (window, origin) in zip(windows, before) {
            XCTAssertEqual(window.frame.minX, origin.x + translation.width, accuracy: 0.5)
            XCTAssertEqual(window.frame.minY, origin.y + translation.height, accuracy: 0.5)
        }
        let parked = try XCTUnwrap(settings.quickAccessStackOrigin)
        XCTAssertEqual(parked.x, before[1].x + translation.width, accuracy: 0.5)
        XCTAssertEqual(parked.y, before[1].y + translation.height, accuracy: 0.5)
    }

    func testRemovingTheLastCardResetsTheStack() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let window = try makeWindow()
        stack.add(window)

        XCTAssertTrue(stack.remove(window))

        XCTAssertTrue(stack.windows.isEmpty)
        XCTAssertEqual(stack.mode, .tab)
    }

    func testTopCardCountsCapturesPushedOffUntilThePileEmpties() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<QuickAccessStackOverflow.maxVisible).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        XCTAssertFalse(try XCTUnwrap(windows.last).stackRole.showsHiddenCapturesPill)

        _ = stack.removeOldest()
        _ = stack.removeOldest()
        let newcomer = try makeWindow()
        stack.add(newcomer)

        XCTAssertEqual(newcomer.stackRole.hiddenCaptureCount, 2)
        XCTAssertTrue(newcomer.stackRole.showsHiddenCapturesPill)
        XCTAssertFalse(windows[3].stackRole.showsHiddenCapturesPill, "Only the top card carries the pill")

        stack.removeAll().forEach { $0.close() }
        let afterEmpty = try makeWindow()
        stack.add(afterEmpty)
        XCTAssertEqual(afterEmpty.stackRole.hiddenCaptureCount, 0)
    }

    func testClearingSpaceBringsTheNextWaitingCaptureBackUnderThePile() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let windows = try (0..<QuickAccessStackOverflow.maxVisible).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        let pushedOff = try XCTUnwrap(stack.removeOldest())
        let newest = try makeWindow()
        stack.add(newest)
        let pushedOffID = try XCTUnwrap(pushedOff.historyEntryID)
        let restored = try makeWindow(entryID: pushedOffID)
        var requested: [UUID] = []

        XCTAssertTrue(stack.remove(newest) { entryID in
            requested.append(entryID)
            return .available(restored)
        })

        XCTAssertEqual(requested, [pushedOffID])
        XCTAssertTrue(stack.windows.first === restored, "The capture comes back at the bottom of the pile")
        XCTAssertEqual(stack.windows.count, QuickAccessStackOverflow.maxVisible)
        XCTAssertEqual(stack.hiddenCaptureCount, 0)
        XCTAssertFalse(try XCTUnwrap(stack.windows.last).stackRole.showsHiddenCapturesPill)
    }

    func testAutoCloseStyleRemovalDoesNotRefill() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<QuickAccessStackOverflow.maxVisible).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        _ = stack.removeOldest()
        let newest = try makeWindow()
        stack.add(newest)

        XCTAssertTrue(stack.remove(newest))

        XCTAssertEqual(stack.windows.count, QuickAccessStackOverflow.maxVisible - 1)
        XCTAssertEqual(stack.hiddenCaptureCount, 1)
    }

    func testPillShowsOnTheParkedTabAndOpensTheWaitingCaptures() throws {
        let stack = QuickAccessStackController(settings: settings, timing: fastTiming)
        let windows = try (0..<QuickAccessStackOverflow.maxVisible).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        let pushedOff = try XCTUnwrap(stack.removeOldest())
        let newest = try makeWindow()
        stack.add(newest)
        settleRunLoop(for: 1.2)

        XCTAssertEqual(stack.mode, .tab)
        XCTAssertTrue(newest.stackRole.showsHiddenCapturesPill)
        XCTAssertEqual(stack.historyRequest, .focus(entryIDs: [try XCTUnwrap(pushedOff.historyEntryID)]))
    }

    func testCapturesProcessedElsewhereStopCounting() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<QuickAccessStackOverflow.maxVisible).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        let pushedOff = try XCTUnwrap(stack.removeOldest())
        let newest = try makeWindow()
        stack.add(newest)

        stack.forgetHiddenCaptures([try XCTUnwrap(pushedOff.historyEntryID)])

        XCTAssertEqual(newest.stackRole.hiddenCaptureCount, 0)
        XCTAssertEqual(stack.historyRequest, .history)
    }

    private func makeWindow(entryID: UUID = UUID()) throws -> QuickAccessWindow {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: 8,
            height: 6,
            bitsPerComponent: 8,
            bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let window = QuickAccessWindow(
            result: CaptureResult(image: image, mode: .area, captureRect: CGRect(x: 0, y: 0, width: 8, height: 6)),
            settings: settings,
            screen: try XCTUnwrap(NSScreen.main),
            shareCoordinator: nil,
            autoUpload: false
        )
        window.historyEntryID = entryID
        return window
    }

    private func settleRunLoop(for interval: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(interval))
    }
}
