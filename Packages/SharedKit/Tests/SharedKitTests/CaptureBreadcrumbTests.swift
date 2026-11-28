// Packages/SharedKit/Tests/SharedKitTests/CaptureBreadcrumbTests.swift
import Testing
@testable import SharedKit

@Suite("CaptureBreadcrumb")
struct CaptureBreadcrumbTests {
    @Test("joins app and window title")
    func appAndWindow() {
        #expect(CaptureBreadcrumb.make(appName: "Safari", windowTitle: "Bug report") == "Safari › Bug report")
    }

    @Test("appends the page URL when known")
    func appendsURL() {
        let breadcrumb = CaptureBreadcrumb.make(
            appName: "Arc",
            windowTitle: "Dashboard",
            pageURL: "https://example.com/dashboard"
        )
        #expect(breadcrumb == "Arc › Dashboard › https://example.com/dashboard")
    }

    @Test("drops the app name suffix browsers add to window titles")
    func stripsAppNameSuffix() {
        #expect(CaptureBreadcrumb.make(appName: "Google Chrome", windowTitle: "Inbox - Google Chrome") == "Google Chrome › Inbox")
        #expect(CaptureBreadcrumb.make(appName: "Firefox", windowTitle: "Docs — Firefox") == "Firefox › Docs")
    }

    @Test("skips blank, duplicate, and missing segments")
    func skipsRedundantSegments() {
        #expect(CaptureBreadcrumb.make(appName: "Finder", windowTitle: "Finder") == "Finder")
        #expect(CaptureBreadcrumb.make(appName: "  Notes ", windowTitle: "   ") == "Notes")
        #expect(CaptureBreadcrumb.make(appName: nil, windowTitle: "Untitled") == "Untitled")
        #expect(CaptureBreadcrumb.make(appName: "Safari", windowTitle: "https://a.com", pageURL: "https://a.com") == "Safari › https://a.com")
        #expect(CaptureBreadcrumb.make(appName: nil, windowTitle: nil) == nil)
        #expect(CaptureBreadcrumb.make(appName: "", windowTitle: "", pageURL: "") == nil)
    }
}
