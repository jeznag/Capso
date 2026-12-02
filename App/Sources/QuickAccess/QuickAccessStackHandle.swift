// App/Sources/QuickAccess/QuickAccessStackHandle.swift
import AppKit
import SwiftUI

/// The thumbnail's mouse surface: a click toggles the stack, a double-click previews, and a drag
/// moves the whole pile. It is AppKit because the pile spans several windows, so the drag has to
/// follow the pointer in screen coordinates rather than within one window.
struct QuickAccessStackHandle: NSViewRepresentable {
    let onClick: () -> Void
    let onDoubleClick: () -> Void
    let onDrag: (QuickAccessStackDrag) -> Void

    func makeNSView(context: Context) -> QuickAccessStackHandleView {
        let view = QuickAccessStackHandleView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: QuickAccessStackHandleView, context: Context) {
        update(nsView)
    }

    private func update(_ view: QuickAccessStackHandleView) {
        view.onClick = onClick
        view.onDoubleClick = onDoubleClick
        view.onDrag = onDrag
    }
}

final class QuickAccessStackHandleView: NSView {
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onDrag: ((QuickAccessStackDrag) -> Void)?

    /// Pointer travel that turns a click into a drag, so a slightly shaky click still expands the stack.
    private static let dragThreshold: CGFloat = 3
    private static let doubleClickCount = 2
    private var pendingClick: Task<Void, Never>?

    // The cards are a non-activating panel; the first click must act rather than just focus it.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= Self.doubleClickCount {
            cancelPendingClick()
            onDoubleClick?()
            return
        }
        if trackDrag(startingWith: event) { return }
        scheduleClick()
    }

    /// Follows the pointer until mouse-up. Returns whether the press became a drag.
    private func trackDrag(startingWith event: NSEvent) -> Bool {
        guard let window else { return false }
        let start = NSEvent.mouseLocation
        var isDragging = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let location = NSEvent.mouseLocation
            let translation = CGSize(width: location.x - start.x, height: location.y - start.y)
            if next.type == .leftMouseUp { break }
            if !isDragging, hypot(translation.width, translation.height) < Self.dragThreshold { continue }
            isDragging = true
            onDrag?(.moved(translation: translation))
        }
        if isDragging { onDrag?(.ended) }
        return isDragging
    }

    /// A single click waits out the double-click interval so double-click-to-preview does not
    /// first fan the stack out.
    private func scheduleClick() {
        cancelPendingClick()
        let interval = NSEvent.doubleClickInterval
        pendingClick = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled, let self else { return }
            self.pendingClick = nil
            self.onClick?()
        }
    }

    private func cancelPendingClick() {
        pendingClick?.cancel()
        pendingClick = nil
    }
}
