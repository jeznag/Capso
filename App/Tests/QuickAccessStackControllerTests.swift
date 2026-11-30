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
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testCollapsedPileKeepsNewestOnTopOfOlderCards() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<3).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 0.4)

        let newest = try XCTUnwrap(windows.last)
        XCTAssertTrue(windows.dropLast().allSatisfy { $0.frame.minX > newest.frame.minX && $0.frame.minY > newest.frame.minY })
        XCTAssertTrue(newest.stackRole.showsStackBadge)
        XCTAssertEqual(newest.stackRole.stackCount, 3)
        XCTAssertFalse(windows[0].stackRole.isTopCard)
    }

    func testExpandingUnfurlsHorizontallyAndCollapsingRestoresThePile() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<3).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 0.4)
        let collapsedFrames = windows.map(\.frame)

        stack.toggleExpanded()
        settleRunLoop(for: 0.4)

        XCTAssertTrue(stack.isExpanded)
        XCTAssertEqual(Set(windows.map(\.frame.minY)).count, 1, "An expanded stack is one horizontal row")
        XCTAssertEqual(Set(windows.map(\.frame.minX)).count, 3)
        XCTAssertTrue(try XCTUnwrap(windows.last).stackRole.showsCollapseButton)

        stack.toggleExpanded()
        settleRunLoop(for: 0.4)

        XCTAssertEqual(windows.map(\.frame), collapsedFrames)
    }

    func testDraggingMovesTheWholePileAndRemembersWhereItWasParked() throws {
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

    func testRemovingDownToOneCardCollapsesTheStack() throws {
        let stack = QuickAccessStackController(settings: settings)
        let windows = try (0..<2).map { _ in try makeWindow() }
        windows.forEach(stack.add)
        settleRunLoop(for: 0.4)
        stack.toggleExpanded()

        XCTAssertTrue(stack.remove(windows[1]))

        XCTAssertFalse(stack.isExpanded)
        XCTAssertFalse(windows[0].stackRole.showsStackBadge)
        XCTAssertTrue(windows[0].stackRole.isTopCard)
    }

    private func makeWindow() throws -> QuickAccessWindow {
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
        return QuickAccessWindow(
            result: CaptureResult(image: image, mode: .area, captureRect: CGRect(x: 0, y: 0, width: 8, height: 6)),
            settings: settings,
            screen: try XCTUnwrap(NSScreen.main),
            shareCoordinator: nil,
            autoUpload: false
        )
    }

    private func settleRunLoop(for interval: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(interval))
    }
}
