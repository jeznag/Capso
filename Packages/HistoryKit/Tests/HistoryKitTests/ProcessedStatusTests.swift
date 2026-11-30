// Packages/HistoryKit/Tests/HistoryKitTests/ProcessedStatusTests.swift
import Foundation
import GRDB
import Testing
@testable import HistoryKit

@Suite("Processed status")
struct ProcessedStatusTests {
    private static let daysBeyondRetention = -60
    private static let daysWithinRetention = -3
    /// SQLite stores dates with millisecond precision.
    private static let storedDateTolerance: TimeInterval = 0.001

    private static func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func daysAgo(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date())!
    }

    private static func makeEntry(createdAt: Date = Date(), mode: HistoryCaptureMode = .area) -> HistoryEntry {
        HistoryEntry(
            createdAt: createdAt,
            captureMode: mode,
            imageWidth: 100,
            imageHeight: 100,
            thumbnailFileName: "thumbnail.jpg",
            fullImageFileName: "capture.png",
            fileSize: 1024
        )
    }

    @Test("new entries start in the Inbox")
    func newEntriesAreUnprocessed() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        let entry = Self.makeEntry()
        try store.insert(entry)

        #expect(try store.fetchAll(processed: .unprocessed).map(\.id) == [entry.id])
        #expect(try store.fetchAll(processed: .processed).isEmpty)
        #expect(try store.count(processed: .unprocessed) == 1)
    }

    @Test("marking processed and unprocessed moves entries between filters")
    func markProcessedAndUnprocessed() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        let first = Self.makeEntry()
        let second = Self.makeEntry()
        let recording = Self.makeEntry(mode: .recording)
        try [first, second, recording].forEach(store.insert)

        let processedAt = Self.daysAgo(Self.daysWithinRetention)
        #expect(try store.markProcessed(ids: [first.id, recording.id], at: processedAt) == 2)

        let processed = try store.fetchAll(processed: .processed)
        #expect(Set(processed.map(\.id)) == [first.id, recording.id])
        #expect(processed.allSatisfy { $0.isProcessed })
        #expect(try store.fetchAll(processed: .unprocessed).map(\.id) == [second.id])
        #expect(try store.fetchAll(filter: .screenshots, processed: .processed).map(\.id) == [first.id])
        #expect(try store.count(processed: .processed) == 2)
        #expect(try store.count(processed: .all) == 3)

        // Re-marking keeps the original timestamp so retention counts from the first time.
        #expect(try store.markProcessed(ids: [first.id], at: Date()) == 0)
        let reread = try #require(try store.fetchAll(processed: .processed).first { $0.id == first.id })
        let storedProcessedAt = try #require(reread.processedAt)
        #expect(abs(storedProcessedAt.timeIntervalSince(processedAt)) < Self.storedDateTolerance)

        #expect(try store.markUnprocessed(ids: [first.id]) == 1)
        #expect(try store.markUnprocessed(ids: [second.id]) == 0)
        #expect(Set(try store.fetchAll(processed: .unprocessed).map(\.id)) == [first.id, second.id])
        #expect(try store.markProcessed(ids: []) == 0)
    }

    @Test("entries can be fetched by ID for Quick Access to mark them processed")
    func fetchEntriesByID() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        let wanted = Self.makeEntry()
        let other = Self.makeEntry()
        try [wanted, other].forEach(store.insert)

        #expect(try store.fetchEntries(ids: [wanted.id, UUID()]).map(\.id) == [wanted.id])
        #expect(try store.fetchEntries(ids: []).isEmpty)
    }

    @Test("PDF pages are not counted in the Inbox")
    func pdfPagesAreExcludedFromProcessedCounts() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        let collection = HistoryCollection(title: "Deck")
        try store.createCollection(collection)
        try store.insertEntryAndAddToCollection(Self.makeEntry(mode: .pdfPage), collectionID: collection.id)
        try store.insert(Self.makeEntry())

        #expect(try store.count(processed: .unprocessed) == 1)
        #expect(try store.fetchAll(processed: .unprocessed).count == 1)
    }

    @Test("context breadcrumb and exported file path round-trip")
    func contextAndExportedPathRoundTrip() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        var entry = Self.makeEntry()
        entry.contextBreadcrumb = "Safari › Bug report"
        try store.insert(entry)
        #expect(try store.fetchAll().first?.contextBreadcrumb == "Safari › Bug report")

        #expect(try store.setContextBreadcrumb(id: entry.id, breadcrumb: "Safari › Bug report › https://example.com"))
        #expect(try store.setExportedFilePath(id: entry.id, path: "/tmp/capture.png"))
        let updated = try store.fetchAll().first
        #expect(updated?.contextBreadcrumb == "Safari › Bug report › https://example.com")
        #expect(updated?.exportedFilePath == "/tmp/capture.png")

        #expect(try store.setExportedFilePath(id: UUID(), path: "/tmp/other.png") == false)
    }

    @Test("retention only deletes processed entries older than the cutoff")
    func retentionSkipsUnprocessedEntries() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HistoryStore(directory: directory)

        let oldDate = Self.daysAgo(Self.daysBeyondRetention)
        let oldUnprocessed = Self.makeEntry(createdAt: oldDate)
        let oldProcessedLongAgo = Self.makeEntry(createdAt: oldDate)
        let oldProcessedRecently = Self.makeEntry(createdAt: oldDate)
        let recentProcessed = Self.makeEntry()
        try [oldUnprocessed, oldProcessedLongAgo, oldProcessedRecently, recentProcessed].forEach(store.insert)
        try store.markProcessed(ids: [oldProcessedLongAgo.id], at: oldDate)
        try store.markProcessed(ids: [oldProcessedRecently.id, recentProcessed.id])

        let entryDirectory = store.entriesDirectory
            .appendingPathComponent(oldProcessedLongAgo.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: entryDirectory, withIntermediateDirectories: true)

        let removed = try HistoryCleanup.enforce(store: store, retention: .oneWeek)

        #expect(removed == 1)
        #expect(!FileManager.default.fileExists(atPath: entryDirectory.path))
        let remaining = Set(try store.fetchAll().map(\.id))
        #expect(remaining == [oldUnprocessed.id, oldProcessedRecently.id, recentProcessed.id])
    }

    @Test("v4 migration adds processed and context columns to an existing v3 database")
    func migrationUpgradesV3Database() throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyID = UUID()
        try Self.createV3Database(in: directory, withEntryID: legacyID)

        let store = try HistoryStore(directory: directory)

        let legacy = try #require(try store.fetchAll().first)
        #expect(legacy.id == legacyID)
        #expect(legacy.processedAt == nil)
        #expect(legacy.contextBreadcrumb == nil)
        #expect(legacy.exportedFilePath == nil)
        #expect(try store.count(processed: .unprocessed) == 1)

        let columns = try DatabaseQueue(path: Self.databasePath(in: directory)).read { db in
            try db.columns(in: HistoryEntry.databaseTableName).map(\.name)
        }
        #expect(columns.contains("processedAt"))
        #expect(columns.contains("contextBreadcrumb"))
        #expect(columns.contains("exportedFilePath"))

        #expect(try store.markProcessed(ids: [legacyID]) == 1)
    }

    private static func databasePath(in directory: URL) -> String {
        directory.appendingPathComponent("history.sqlite").path
    }

    /// Builds the schema exactly as shipped through `v3_add_history_collections`, with one row,
    /// so the test exercises a real upgrade rather than a fresh install.
    private static func createV3Database(in directory: URL, withEntryID entryID: UUID) throws {
        let dbQueue = try DatabaseQueue(path: databasePath(in: directory))
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_create_history") { db in
            try db.execute(sql: """
                CREATE TABLE history_entries (
                    id TEXT PRIMARY KEY,
                    createdAt DATETIME NOT NULL,
                    captureMode TEXT NOT NULL,
                    imageWidth INTEGER NOT NULL,
                    imageHeight INTEGER NOT NULL,
                    sourceAppName TEXT,
                    sourceAppBundleID TEXT,
                    sourceWindowTitle TEXT,
                    thumbnailFileName TEXT NOT NULL,
                    fullImageFileName TEXT NOT NULL,
                    annotationFileName TEXT,
                    fileSize INTEGER NOT NULL
                )
                """)
        }
        migrator.registerMigration("v2_add_cloud_url") { db in
            try db.execute(sql: "ALTER TABLE history_entries ADD COLUMN cloudURL TEXT")
        }
        migrator.registerMigration("v3_add_history_collections") { db in
            try db.execute(sql: """
                CREATE TABLE history_collections (
                    id TEXT PRIMARY KEY, title TEXT NOT NULL,
                    createdAt DATETIME NOT NULL, updatedAt DATETIME NOT NULL
                );
                CREATE TABLE history_collection_items (
                    id TEXT PRIMARY KEY,
                    collectionID TEXT NOT NULL REFERENCES history_collections(id) ON DELETE CASCADE,
                    entryID TEXT NOT NULL REFERENCES history_entries(id) ON DELETE CASCADE,
                    sortOrder INTEGER NOT NULL
                );
                """)
        }
        try migrator.migrate(dbQueue)
        try dbQueue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO history_entries
                        (id, createdAt, captureMode, imageWidth, imageHeight,
                         thumbnailFileName, fullImageFileName, fileSize)
                    VALUES (?, ?, 'area', 100, 100, 'thumbnail.jpg', 'capture.png', 1024)
                    """,
                arguments: [entryID, Date()]
            )
        }
    }
}
