// App/Sources/QuickAccess/QuickAccessStackController.swift
import AppKit
import Observation
import SharedKit

/// What a card shows about the pile it belongs to.
@MainActor
@Observable
final class QuickAccessCardStackRole {
    var stackCount = 1
    var isTopCard = true
    var mode: QuickAccessStackPresentation.Mode = .fullSize
    /// Captures pushed off the pile since it was last empty; they are only reachable through History.
    var hiddenCaptureCount = 0

    var showsTab: Bool { isTopCard && mode == .tab }
    var showsStackBadge: Bool { isTopCard && stackCount > 1 && mode == .fullSize }
    var showsCollapseButton: Bool { isTopCard && mode == .expanded }
    var showsHiddenCapturesPill: Bool { isTopCard && hiddenCaptureCount > 0 && mode != .tab }
}

/// A drag on a card's thumbnail, which moves the whole pile.
enum QuickAccessStackDrag {
    case moved(translation: CGSize)
    case ended
}

/// Keeps the Quick Access cards in one pile the user can park anywhere. A new capture shows full
/// size, then shrinks to a small tab; resting the pointer on it unfurls a horizontal row.
@MainActor
final class QuickAccessStackController {
    private let settings: AppSettings
    private var state = QuickAccessStackState<QuickAccessWindow>()
    private var presentation: QuickAccessStackPresentation
    private var overflow = QuickAccessStackOverflow()
    private var hoveredCards = Set<ObjectIdentifier>()
    /// Cards ordered out because only the top card shows as the tab.
    private var cardsHiddenBehindTab = Set<ObjectIdentifier>()
    private var deadlineTask: Task<Void, Never>?
    /// Set while the pile follows the pointer; the drag is persisted only when it ends.
    private var dragOrigin: CGPoint?
    private var dragStartOrigin: CGPoint?

    init(settings: AppSettings, timing: QuickAccessStackPresentation.Timing = .standard) {
        self.settings = settings
        self.presentation = QuickAccessStackPresentation(timing: timing)
    }

    /// Oldest first; the last window is the top of the pile.
    var windows: [QuickAccessWindow] { state.cards }
    var mode: QuickAccessStackPresentation.Mode { presentation.mode }
    /// The card under the pointer, which Space enlarges in preference to the key card.
    var hoveredWindow: QuickAccessWindow? {
        state.cards.last { hoveredCards.contains($0.id) }
    }

    /// Adds a new capture to the top of the pile, placed immediately so its entrance
    /// animation lands where it will stay.
    func add(_ window: QuickAccessWindow) {
        state.add(window)
        presentation.captureAdded(at: .now)
        layout(animated: true, placingImmediately: window)
        scheduleNextDeadline()
    }

    func remove(_ window: QuickAccessWindow) -> Bool {
        guard state.remove(id: window.id) else { return false }
        forget(window)
        if state.isEmpty { resetPresentation() }
        layout(animated: true)
        return true
    }

    func removeOldest() -> QuickAccessWindow? {
        guard let oldest = state.removeOldest() else { return nil }
        overflow.recordPushedOff()
        forget(oldest)
        layout(animated: true)
        return oldest
    }

    func removeAll() -> [QuickAccessWindow] {
        let removed = state.removeAll()
        removed.forEach(forget)
        resetPresentation()
        return removed
    }

    func toggleExpanded() {
        presentation.toggle()
        layout(animated: true)
        raiseInPileOrder()
        scheduleNextDeadline()
    }

    func hoverChanged(_ window: QuickAccessWindow, isHovering: Bool) {
        guard state.contains(window.id), dragStartOrigin == nil else { return }
        let wasInside = !hoveredCards.isEmpty
        if isHovering {
            hoveredCards.insert(window.id)
        } else {
            hoveredCards.remove(window.id)
        }
        let isInside = !hoveredCards.isEmpty
        guard isInside != wasInside else { return }
        if isInside {
            presentation.pointerEntered(at: .now)
        } else {
            presentation.pointerExited(at: .now)
        }
        scheduleNextDeadline()
    }

    func handleDrag(_ drag: QuickAccessStackDrag) {
        switch drag {
        case .moved(let translation):
            moveStack(by: translation)
        case .ended:
            finishMovingStack()
        }
    }

    // MARK: - Presentation timing

    private func scheduleNextDeadline() {
        deadlineTask?.cancel()
        guard let deadline = presentation.nextDeadline else { return }
        let delay = max(0, deadline.timeIntervalSinceNow)
        deadlineTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.deadlineReached()
        }
    }

    private func deadlineReached() {
        // Hover events can be lost while a window resizes under a still pointer; trust its position.
        if !presentation.isPointerInside, isPointerOverVisibleCard() {
            presentation.pointerEntered(at: .now)
        }
        if presentation.tick(at: .now) {
            layout(animated: true)
            raiseInPileOrder()
        }
        scheduleNextDeadline()
    }

    private func resetPresentation() {
        presentation.reset()
        overflow.reset()
        deadlineTask?.cancel()
        deadlineTask = nil
    }

    private func isPointerOverVisibleCard() -> Bool {
        let pointer = NSEvent.mouseLocation
        return state.cards.contains { $0.isVisible && $0.frame.contains(pointer) }
    }

    private func forget(_ window: QuickAccessWindow) {
        hoveredCards.remove(window.id)
        cardsHiddenBehindTab.remove(window.id)
    }

    // MARK: - Dragging

    private func moveStack(by translation: CGSize) {
        guard let newest = state.cards.last else { return }
        if dragStartOrigin == nil {
            presentation.dragBegan()
            scheduleNextDeadline()
        }
        let start = dragStartOrigin ?? displayedOrigin(for: newest)
        dragStartOrigin = start
        dragOrigin = CGPoint(x: start.x + translation.width, y: start.y + translation.height)
        layout(animated: false)
    }

    private func finishMovingStack() {
        guard let dragOrigin, let newest = state.cards.last else { return }
        self.dragOrigin = nil
        dragStartOrigin = nil
        let screen = screen(containing: dragOrigin) ?? newest.targetScreen
        settings.quickAccessStackOrigin = clampedForCurrentMode(dragOrigin, screen: screen)
        layout(animated: true)
    }

    // MARK: - Layout

    private func layout(animated: Bool, placingImmediately newcomer: QuickAccessWindow? = nil) {
        guard let newest = state.cards.last else { return }
        let origin = dragOrigin ?? displayedOrigin(for: newest)
        let screen = screen(containing: origin) ?? newest.targetScreen
        // Roles first: a card's content must switch to the tab (or back) before its window resizes.
        updateRoles()
        let frames = frames(origin: origin, visibleFrame: screen.visibleFrame)
        for (window, frame) in zip(state.cards, frames) {
            window.moveToStackFrame(frame, animated: animated && window !== newcomer)
        }
        updateTabVisibility()
    }

    private func frames(origin: CGPoint, visibleFrame: CGRect) -> [CGRect] {
        guard presentation.mode != .tab else {
            // Only the top card shows; the rest wait, hidden, exactly behind it.
            let tabFrame = CGRect(origin: origin, size: QuickAccessWindow.tabSize)
            return Array(repeating: tabFrame, count: state.count)
        }
        return QuickAccessStackLayout.frames(
            cardCount: state.count,
            cardSize: QuickAccessWindow.cardSize,
            topCardOrigin: origin,
            isExpanded: presentation.mode == .expanded,
            visibleFrame: visibleFrame
        )
    }

    private func updateTabVisibility() {
        let isTab = presentation.mode == .tab
        var didReveal = false
        for (index, window) in state.cards.enumerated() {
            let shouldHide = isTab && index < state.count - 1
            if shouldHide, !cardsHiddenBehindTab.contains(window.id) {
                cardsHiddenBehindTab.insert(window.id)
                window.orderOut(nil)
            } else if !shouldHide, cardsHiddenBehindTab.remove(window.id) != nil {
                window.orderFrontRegardless()
                // Ordering back in hands the card's root view first-responder status, which would
                // reveal its toolbar as though it were focused.
                window.makeFirstResponder(nil)
                didReveal = true
            }
        }
        // Revealed cards are older, so they came in above the card that was the tab.
        if didReveal { raiseInPileOrder() }
    }

    /// The parked position (or the configured corner of the newest capture's screen),
    /// pulled in so whatever is showing — the tab or full-size cards — fits on screen.
    private func displayedOrigin(for newest: QuickAccessWindow) -> CGPoint {
        if let parked = settings.quickAccessStackOrigin, let screen = screen(containing: parked) {
            return clampedForCurrentMode(parked, screen: screen)
        }
        let screen = newest.targetScreen
        let corner = QuickAccessStackGeometry.frame(
            position: settings.quickAccessPosition,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            windowSize: QuickAccessWindow.tabSize,
            stackIndex: 0,
            stackCount: 1
        ).origin
        return clampedForCurrentMode(corner, screen: screen)
    }

    private func clampedForCurrentMode(_ origin: CGPoint, screen: NSScreen) -> CGPoint {
        let isTab = presentation.mode == .tab
        return QuickAccessStackLayout.clampedTopCardOrigin(
            origin,
            cardSize: isTab ? QuickAccessWindow.tabSize : QuickAccessWindow.cardSize,
            cardCount: isTab ? 1 : state.count,
            visibleFrame: screen.visibleFrame
        )
    }

    private func screen(containing origin: CGPoint) -> NSScreen? {
        let tabCenter = CGPoint(
            x: origin.x + QuickAccessWindow.tabSize.width / 2,
            y: origin.y + QuickAccessWindow.tabSize.height / 2
        )
        return NSScreen.screens.first { $0.frame.contains(tabCenter) }
    }

    private func updateRoles() {
        for (index, window) in state.cards.enumerated() {
            window.stackRole.stackCount = state.count
            window.stackRole.isTopCard = index == state.count - 1
            window.stackRole.mode = presentation.mode
            window.stackRole.hiddenCaptureCount = overflow.hiddenCount
        }
    }

    /// Clicking a card in an expanded row can raise it; collapsing must put the newest back on top.
    private func raiseInPileOrder() {
        state.cards
            .filter { $0.isVisible && !cardsHiddenBehindTab.contains($0.id) }
            .forEach { $0.orderFrontRegardless() }
    }
}
