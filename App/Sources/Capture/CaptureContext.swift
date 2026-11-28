// App/Sources/Capture/CaptureContext.swift
import CoreGraphics
import Foundation
import SharedKit

/// Where a capture came from, recorded in History and on the saved file.
///
/// The base breadcrumb ("App › Window title") is known immediately. When the user opted in,
/// the browser page URL arrives asynchronously; it is looked up once and shared by History
/// and the saved file's Finder metadata.
struct CaptureContext: Sendable {
    private static let normalWindowLayer = 0

    let sourceAppName: String?
    let baseBreadcrumb: String?
    private let fullBreadcrumbTask: Task<String?, Never>?

    init(appName: String?, bundleIdentifier: String?, windowTitle: String?, includesPageURL: Bool) {
        let baseBreadcrumb = CaptureBreadcrumb.make(appName: appName, windowTitle: windowTitle)
        self.sourceAppName = appName
        self.baseBreadcrumb = baseBreadcrumb
        guard includesPageURL, BrowserPageURLReader.supports(bundleIdentifier: bundleIdentifier) else {
            fullBreadcrumbTask = nil
            return
        }
        fullBreadcrumbTask = Task.detached(priority: .utility) {
            guard let pageURL = await BrowserPageURLReader.pageURL(bundleIdentifier: bundleIdentifier) else {
                return baseBreadcrumb
            }
            return CaptureBreadcrumb.make(appName: appName, windowTitle: windowTitle, pageURL: pageURL)
        }
    }

    /// The breadcrumb including the page URL once the lookup finishes (or the base one without it).
    var fullBreadcrumb: String? {
        get async { await fullBreadcrumbTask?.value ?? baseBreadcrumb }
    }

    /// Title of the frontmost normal window owned by `processID`. Window titles of other apps
    /// are only readable with Screen Recording access, which Capso already needs to capture.
    static func frontWindowTitle(ownerProcessID processID: pid_t) -> String? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        // The list is ordered front to back, so the first match is the frontmost window.
        return windows.lazy
            .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == processID }
            .filter { ($0[kCGWindowLayer as String] as? Int) == Self.normalWindowLayer }
            .compactMap { $0[kCGWindowName as String] as? String }
            .first { !$0.isEmpty }
    }
}
