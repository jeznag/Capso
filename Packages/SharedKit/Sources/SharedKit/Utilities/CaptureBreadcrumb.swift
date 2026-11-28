// Packages/SharedKit/Sources/SharedKit/Utilities/CaptureBreadcrumb.swift
import Foundation

/// Builds the "App › Window title › URL" line that records where a capture came from.
public enum CaptureBreadcrumb {
    public static let separator = " › "

    /// Separators apps use when appending their own name to a window title,
    /// e.g. "Inbox - Google Chrome".
    private static let appNameSuffixSeparators = [" - ", " – ", " — "]

    /// Returns `nil` when there is nothing meaningful to record.
    public static func make(appName: String?, windowTitle: String?, pageURL: String? = nil) -> String? {
        let app = trimmed(appName)
        let title = trimmed(windowTitle).map { removingAppNameSuffix(from: $0, appName: app) }
        let url = trimmed(pageURL)

        var segments: [String] = []
        if let app { segments.append(app) }
        if let title, !title.isEmpty, title != app { segments.append(title) }
        if let url, url != title { segments.append(url) }
        return segments.isEmpty ? nil : segments.joined(separator: separator)
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func removingAppNameSuffix(from title: String, appName: String?) -> String {
        guard let appName else { return title }
        for separator in appNameSuffixSeparators where title.hasSuffix(separator + appName) {
            return String(title.dropLast(separator.count + appName.count))
        }
        return title
    }
}
