// App/Sources/QuickAccess/QuickAccessQuickLookWindow.swift
import AppKit
import SharedKit

/// A Quick Look style enlargement of one Quick Access screenshot: Space on a card opens it, and
/// Space, Escape or a click anywhere closes it. Left and right arrows step through the stack.
@MainActor
final class QuickAccessQuickLookWindow: NSPanel {
    var onDismiss: (() -> Void)?
    var onNavigate: ((Int) -> Void)?

    private static let cornerRadius: CGFloat = 12
    private enum KeyCode {
        static let space: UInt16 = 49
        static let escape: UInt16 = 53
        static let leftArrow: UInt16 = 123
        static let rightArrow: UInt16 = 124
    }

    private let imageView = NSImageView()
    private var clickMonitors: [Any] = []

    override var canBecomeKey: Bool { true }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Above the stack it was opened from, and so above Focus Bear's routine and covers.
        level = CapsoWindowLevel.overlay + 1
        collectionBehavior = QuickAccessWindow.spaceBehavior
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = Self.cornerRadius
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        imageView.layer?.backgroundColor = NSColor.black.cgColor
        imageView.autoresizingMask = [.width, .height]
        imageView.setAccessibilityLabel(String(localized: "Enlarged screenshot"))
        imageView.setAccessibilityHelp(String(localized: "Press Space or Escape to close. Use the arrow keys for the other screenshots."))
        contentView = imageView
    }

    /// Shows `image` centred on `screen`, replacing whatever was shown.
    func show(_ image: CGImage, on screen: NSScreen) {
        imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        let frame = QuickAccessQuickLookLayout.frame(
            imagePixelSize: CGSize(width: image.width, height: image.height),
            visibleFrame: screen.visibleFrame
        )
        setFrame(frame, display: true)
        guard !isVisible else { return }
        orderFrontRegardless()
        makeKey()
        installClickMonitors()
    }

    override func close() {
        removeClickMonitors()
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleKey(event) { return }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            onDismiss?()
            return
        }
        super.sendEvent(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case KeyCode.space, KeyCode.escape:
            if event.keyCode == KeyCode.escape {
                // Holding Escape would otherwise beep once the preview is gone (#356).
                EscapeKeyPressSwallower.shared.swallowRemainder(of: event)
            }
            onDismiss?()
        case KeyCode.leftArrow:
            onNavigate?(-1)
        case KeyCode.rightArrow:
            onNavigate?(1)
        default:
            return false
        }
        return true
    }

    /// A click anywhere else — another app or another Capso window — closes the preview.
    private func installClickMonitors() {
        guard clickMonitors.isEmpty else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            Task { @MainActor in self?.onDismiss?() }
        }) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            if let self, event.window !== self { self.onDismiss?() }
            return event
        }) {
            clickMonitors.append(local)
        }
    }

    private func removeClickMonitors() {
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
    }
}
