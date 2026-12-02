import AppKit
import CaptureKit
import SharedKit
import SwiftUI
import XCTest
@testable import Capso

/// Report 2026-12-01_21-11-29: annotating a card took it out of the stack. It now stays, and an
/// annotation that is saved, copied or pinned replaces the card's image.
@MainActor
final class QuickAccessAnnotateTests: XCTestCase {
    private var suiteName = ""
    private var settings: AppSettings!

    override func setUpWithError() throws {
        suiteName = "QuickAccessAnnotateTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        settings = AppSettings(defaults: defaults)
        settings.quickAccessAutoClose = false
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testAnnotatingKeepsTheCardInTheStack() throws {
        let coordinator = CaptureCoordinator(settings: settings)
        let window = coordinator.showQuickAccess(
            for: try makeResult(width: 8, height: 6),
            entryID: UUID(),
            autoUpload: false
        )
        defer {
            coordinator.annotationWindow?.close()
            coordinator.closeAllQuickAccess()
        }

        window.onAnnotate?()

        XCTAssertNotNil(coordinator.annotationWindow)
        XCTAssertTrue(coordinator.hasQuickAccess, "The card must stay in the stack while it is annotated")
    }

    func testSavedAnnotationReplacesTheCardImage() throws {
        let window = QuickAccessWindow(
            result: try makeResult(width: 8, height: 6),
            settings: settings,
            screen: try XCTUnwrap(NSScreen.main),
            shareCoordinator: nil,
            autoUpload: false
        )
        let annotated = try makeImage(width: 16, height: 12)

        window.replaceCaptureImage(annotated)

        XCTAssertTrue(window.isAnnotated)
        XCTAssertTrue(window.capture.image === annotated)
        let view = try XCTUnwrap(window.contentView as? NSHostingView<QuickAccessView>).rootView
        XCTAssertTrue(view.captureImage === annotated)
        XCTAssertEqual(view.dimensions, "16×12")
    }

    private func makeResult(width: Int, height: Int) throws -> CaptureResult {
        CaptureResult(
            image: try makeImage(width: width, height: height),
            mode: .area,
            captureRect: CGRect(x: 0, y: 0, width: width, height: height)
        )
    }

    private func makeImage(width: Int, height: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }
}
