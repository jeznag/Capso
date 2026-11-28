// Packages/SharedKit/Sources/SharedKit/Utilities/CaptureFinderMetadata.swift
import Darwin
import Foundation

/// Finder metadata written onto saved captures so a Finder Smart Folder
/// (e.g. "Tags is Unprocessed") can act as a screenshot inbox outside Capso.
public enum CaptureFinderMetadata {
    public static let unprocessedTag = "Unprocessed"
    public static let processedTag = "Processed"

    /// Extended attribute behind Finder's "Where from" field and Spotlight's `kMDItemWhereFroms`.
    /// Unlike the Finder comment (kept in .DS_Store), it is writable with public API.
    static let whereFromsAttributeName = "com.apple.metadata:kMDItemWhereFroms"

    public enum MetadataError: Error, Equatable {
        case extendedAttributeWriteFailed(errno: Int32)
    }

    /// Tags a freshly saved capture as unprocessed and with the app it came from.
    public static func tagNewCapture(at url: URL, sourceAppName: String?) throws {
        var tags = [unprocessedTag]
        if let appName = sourceAppName?.trimmingCharacters(in: .whitespacesAndNewlines), !appName.isEmpty {
            tags.append(appName)
        }
        try updateTags(at: url) { existing in merged(existing, adding: tags) }
    }

    /// Swaps the processed/unprocessed status tag, leaving every other tag in place.
    public static func setProcessedTag(_ isProcessed: Bool, at url: URL) throws {
        let statusTag = isProcessed ? processedTag : unprocessedTag
        try updateTags(at: url) { existing in
            merged(existing.filter { $0 != unprocessedTag && $0 != processedTag }, adding: [statusTag])
        }
    }

    public static func tags(at url: URL) throws -> [String] {
        var freshURL = url
        freshURL.removeAllCachedResourceValues()
        return try freshURL.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
    }

    /// Records where the capture came from; Finder shows it as "Where from" in Get Info.
    public static func setWhereFroms(_ values: [String], at url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        let result = data.withUnsafeBytes { buffer in
            setxattr(url.path, whereFromsAttributeName, buffer.baseAddress, buffer.count, 0, 0)
        }
        guard result == 0 else { throw MetadataError.extendedAttributeWriteFailed(errno: errno) }
    }

    public static func whereFroms(at url: URL) -> [String] {
        let size = getxattr(url.path, whereFromsAttributeName, nil, 0, 0, 0)
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let readSize = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, whereFromsAttributeName, buffer.baseAddress, size, 0, 0)
        }
        guard readSize == size else { return [] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String] ?? []
    }

    private static func updateTags(at url: URL, _ transform: ([String]) -> [String]) throws {
        let updated = transform(try tags(at: url))
        // `URLResourceValues.tagNames` is read-only in Swift; NSURL still accepts the key for writing.
        try (url as NSURL).setResourceValue(updated, forKey: .tagNamesKey)
    }

    private static func merged(_ existing: [String], adding newTags: [String]) -> [String] {
        existing + newTags.filter { !existing.contains($0) }
    }
}
