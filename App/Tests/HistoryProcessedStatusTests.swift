import HistoryKit
import SharedKit
import XCTest
@testable import Capso

@MainActor
final class HistoryProcessedStatusTests: XCTestCase {
    private var directory: URL!
    private var defaultsSuiteName: String!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaultsSuiteName = "test.historyProcessedStatus.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults().removePersistentDomain(forName: defaultsSuiteName)
    }

    func testMarkingProcessedMovesEntryOutOfInboxAndSwapsFinderTag() throws {
        let (coordinator, entry, exportedURL) = try makeCoordinatorWithExportedEntry()

        coordinator.loadEntries()
        XCTAssertEqual(coordinator.currentProcessedFilter, .unprocessed)
        XCTAssertEqual(coordinator.entries.map(\.id), [entry.id])

        coordinator.setProcessed(true, for: [entry])

        XCTAssertTrue(coordinator.entries.isEmpty)
        XCTAssertEqual(coordinator.processedCount(for: .processed), 1)
        XCTAssertEqual(try CaptureFinderMetadata.tags(at: exportedURL), ["Safari", CaptureFinderMetadata.processedTag])

        coordinator.setProcessedFilter(.processed)
        XCTAssertEqual(coordinator.entries.map(\.id), [entry.id])
        coordinator.setProcessed(false, for: coordinator.entries)

        XCTAssertTrue(coordinator.entries.isEmpty)
        XCTAssertEqual(coordinator.processedCount(for: .unprocessed), 1)
        XCTAssertEqual(try CaptureFinderMetadata.tags(at: exportedURL), ["Safari", CaptureFinderMetadata.unprocessedTag])
    }

    func testFinderTagsAreLeftAloneWhenDisabled() throws {
        let (coordinator, entry, exportedURL) = try makeCoordinatorWithExportedEntry()
        coordinator.settings.finderMetadataEnabled = false

        coordinator.setProcessed(true, for: [entry])

        XCTAssertEqual(coordinator.processedCount(for: .processed), 1)
        XCTAssertEqual(try CaptureFinderMetadata.tags(at: exportedURL), [CaptureFinderMetadata.unprocessedTag, "Safari"])
    }

    func testBaseBreadcrumbIsAvailableWithoutPageURLLookup() async {
        let context = CaptureContext(
            appName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            windowTitle: "Bug report",
            includesPageURL: false
        )

        XCTAssertEqual(context.baseBreadcrumb, "Safari › Bug report")
        let fullBreadcrumb = await context.fullBreadcrumb
        XCTAssertEqual(fullBreadcrumb, "Safari › Bug report")
    }

    private func makeCoordinatorWithExportedEntry() throws -> (HistoryCoordinator, HistoryEntry, URL) {
        let store = try HistoryStore(directory: directory.appendingPathComponent("store", isDirectory: true))
        let settings = AppSettings(defaults: UserDefaults(suiteName: defaultsSuiteName)!)
        let coordinator = HistoryCoordinator(settings: settings, store: store)

        let exportedURL = directory.appendingPathComponent("capture.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: exportedURL)
        try CaptureFinderMetadata.tagNewCapture(at: exportedURL, sourceAppName: "Safari")

        let entry = HistoryEntry(
            captureMode: .area,
            imageWidth: 10,
            imageHeight: 10,
            sourceAppName: "Safari",
            thumbnailFileName: "thumbnail.jpg",
            fullImageFileName: "capture.png",
            fileSize: 4,
            contextBreadcrumb: "Safari › Bug report",
            exportedFilePath: exportedURL.path
        )
        try store.insert(entry)
        return (coordinator, entry, exportedURL)
    }
}
