// App/Sources/Capture/BrowserPageURLReader.swift
import AppKit
import ApplicationServices

/// Looks up the URL of the page showing in a supported browser's front window.
///
/// Accessibility is tried first: it reads WebKit windows (Safari, and in-app browsers such as
/// Focus Bear's) without any new prompt when Capso already has Accessibility access. Scriptable
/// browsers then fall back to Apple Events, whose first use per browser shows macOS's
/// Automation prompt — which is why callers only use this when the user has opted in.
enum BrowserPageURLReader {
    private struct SupportedBrowser {
        let bundleIdentifierPrefix: String
        /// `nil` for apps without an AppleScript dictionary.
        let frontPageURLScript: String?
    }

    private static let chromiumFrontPageURLScript = "URL of active tab of front window"

    private static let supportedBrowsers = [
        SupportedBrowser(
            bundleIdentifierPrefix: "com.apple.Safari",
            frontPageURLScript: "URL of current tab of front window"
        ),
        SupportedBrowser(bundleIdentifierPrefix: "com.google.Chrome", frontPageURLScript: chromiumFrontPageURLScript),
        SupportedBrowser(bundleIdentifierPrefix: "company.thebrowser.Browser", frontPageURLScript: chromiumFrontPageURLScript),
        // Focus Bear's browser is a window of the main app; dev builds append a suffix to the ID.
        SupportedBrowser(bundleIdentifierPrefix: "com.App.EarnYourScreentime", frontPageURLScript: nil),
    ]

    private static let webPageSchemes: Set<String> = ["http", "https"]
    private static let osascriptURL = URL(fileURLWithPath: "/usr/bin/osascript")
    private static let appleScriptTimeoutSeconds: TimeInterval = 3
    private static let accessibilityTimeoutSeconds: Float = 1
    private static let webAreaRole = "AXWebArea"
    /// Web areas sit a few levels below the window (window › split group › tab › scroll area).
    private static let maxWebAreaSearchDepth = 8

    static func supports(bundleIdentifier: String?) -> Bool {
        browser(for: bundleIdentifier) != nil
    }

    static func pageURL(bundleIdentifier: String?) async -> String? {
        guard let bundleIdentifier, let browser = browser(for: bundleIdentifier) else { return nil }
        if let url = accessibilityPageURL(bundleIdentifier: bundleIdentifier) {
            return url
        }
        guard let script = browser.frontPageURLScript else { return nil }
        let source = "tell application id \"\(bundleIdentifier)\" to get \(script)"
        return webPageURL(from: await runAppleScript(source))
    }

    private static func browser(for bundleIdentifier: String?) -> SupportedBrowser? {
        guard let bundleIdentifier else { return nil }
        return supportedBrowsers.first { bundleIdentifier.hasPrefix($0.bundleIdentifierPrefix) }
    }

    private static func webPageURL(from candidate: String?) -> String? {
        guard let candidate = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              let scheme = URL(string: candidate)?.scheme?.lowercased(),
              webPageSchemes.contains(scheme) else { return nil }
        return candidate
    }

    // MARK: - Accessibility

    private static func accessibilityPageURL(bundleIdentifier: String) -> String? {
        // Checking trust without the prompt option never shows a dialog.
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
        else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, accessibilityTimeoutSeconds)
        guard let window: AXUIElement = attribute(kAXFocusedWindowAttribute, of: appElement)
                ?? attribute(kAXMainWindowAttribute, of: appElement),
              let webArea = findWebArea(in: window, depth: 0),
              let url: URL = attribute(kAXURLAttribute, of: webArea) else { return nil }
        return webPageURL(from: url.absoluteString)
    }

    private static func findWebArea(in element: AXUIElement, depth: Int) -> AXUIElement? {
        if let role: String = attribute(kAXRoleAttribute, of: element), role == webAreaRole {
            return element
        }
        guard depth < maxWebAreaSearchDepth,
              let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: element) else { return nil }
        for child in children {
            if let webArea = findWebArea(in: child, depth: depth + 1) {
                return webArea
            }
        }
        return nil
    }

    private static func attribute<Value>(_ name: String, of element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }

    // MARK: - Apple Events

    /// Runs the script out of process so a pending Automation prompt can't block Capso.
    private static func runAppleScript(_ source: String) async -> String? {
        let process = Process()
        process.executableURL = osascriptURL
        process.arguments = ["-e", source]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                let data = output.fileHandleForReading.readDataToEndOfFile()
                let succeeded = finished.terminationStatus == 0 && finished.terminationReason == .exit
                continuation.resume(returning: succeeded ? String(data: data, encoding: .utf8) : nil)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: nil)
                return
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + appleScriptTimeoutSeconds) {
                if process.isRunning { process.terminate() }
            }
        }
    }
}
