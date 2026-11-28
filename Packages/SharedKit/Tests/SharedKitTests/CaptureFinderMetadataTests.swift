// Packages/SharedKit/Tests/SharedKitTests/CaptureFinderMetadataTests.swift
import Foundation
import Testing
@testable import SharedKit

@Suite("CaptureFinderMetadata")
struct CaptureFinderMetadataTests {
    private static func makeTemporaryFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: url)
        return url
    }

    @Test("new captures are tagged Unprocessed plus the source app")
    func tagsNewCapture() throws {
        let url = try Self.makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }

        try CaptureFinderMetadata.tagNewCapture(at: url, sourceAppName: "Focus Bear")

        #expect(try CaptureFinderMetadata.tags(at: url) == [CaptureFinderMetadata.unprocessedTag, "Focus Bear"])
    }

    @Test("toggling the status swaps only the status tag")
    func swapsStatusTag() throws {
        let url = try Self.makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try CaptureFinderMetadata.tagNewCapture(at: url, sourceAppName: "Safari")

        try CaptureFinderMetadata.setProcessedTag(true, at: url)
        #expect(try CaptureFinderMetadata.tags(at: url) == ["Safari", CaptureFinderMetadata.processedTag])

        try CaptureFinderMetadata.setProcessedTag(false, at: url)
        #expect(try CaptureFinderMetadata.tags(at: url) == ["Safari", CaptureFinderMetadata.unprocessedTag])
    }

    @Test("skips a blank source app name")
    func ignoresBlankAppName() throws {
        let url = try Self.makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }

        try CaptureFinderMetadata.tagNewCapture(at: url, sourceAppName: "  ")

        #expect(try CaptureFinderMetadata.tags(at: url) == [CaptureFinderMetadata.unprocessedTag])
    }

    @Test("Where from round-trips through the extended attribute")
    func whereFromsRoundTrip() throws {
        let url = try Self.makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }

        try CaptureFinderMetadata.setWhereFroms(["Safari › Bug report"], at: url)

        #expect(CaptureFinderMetadata.whereFroms(at: url) == ["Safari › Bug report"])
    }

    @Test("writing Where from to a missing file throws")
    func whereFromsMissingFileThrows() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(throws: CaptureFinderMetadata.MetadataError.self) {
            try CaptureFinderMetadata.setWhereFroms(["x"], at: url)
        }
    }
}
