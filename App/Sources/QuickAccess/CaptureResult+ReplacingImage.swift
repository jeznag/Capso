// App/Sources/QuickAccess/CaptureResult+ReplacingImage.swift
import CaptureKit
import CoreGraphics

extension CaptureResult {
    /// The same capture with a new image, such as its annotated version.
    func replacingImage(_ image: CGImage) -> CaptureResult {
        CaptureResult(
            image: image,
            mode: mode,
            captureRect: captureRect,
            windowName: windowName,
            appName: appName,
            appBundleIdentifier: appBundleIdentifier,
            timestamp: timestamp,
            displayID: displayID
        )
    }
}
