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
    var isExpanded = false

    var showsStackBadge: Bool { isTopCard && stackCount > 1 && !isExpanded }
    var showsCollapseButton: Bool { isTopCard && isExpanded }
}

/// A drag on a card's thumbnail, which moves the whole pile.
enum QuickAccessStackDrag {
    case moved(translation: CGSize)
    case ended
}

/// Keeps the Quick Access cards in one pile the user can park anywhere, fan out into a
/// horizontal row, and collapse again.
@MainActor
final class QuickAccessStackController {
    private let settings: AppSettings
    private var state = QuickAccessStackState<QuickAccessWindow>()
    /// Set while the pile follows the pointer; the drag is persisted only when it ends.
    private var dragOrigin: CGPoint?
    private var dragStartOrigin: CGPoint?

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Oldest first; the last window is the top of the pile.
    var windows: [QuickAccessWindow] { state.cards }
    var isExpanded: Bool { state.isExpanded }

    /// Adds a new capture to the top of the pile, placed immediately so its entrance
    /// animation lands where it will stay.
    func add(_ window: QuickAccessWindow) {
        state.add(window)
        layout(animated: true, placingImmediately: window)
    }

    func remove(_ window: QuickAccessWindow) -> Bool {
        guard state.remove(id: window.id) else { return false }
        layout(animated: true)
        return true
    }

    func removeOldest() -> QuickAccessWindow? {
        let oldest = state.removeOldest()
        layout(animated: true)
        return oldest
    }

    func removeAll() -> [QuickAccessWindow] {
        state.removeAll()
    }

    func toggleExpanded() {
        state.toggleExpanded()
        layout(animated: true)
        raiseInPileOrder()
    }

    func handleDrag(_ drag: QuickAccessStackDrag) {
        switch drag {
        case .moved(let translation):
            moveStack(by: translation)
        case .ended:
            finishMovingStack()
        }
    }

    private func moveStack(by translation: CGSize) {
        guard let newest = state.cards.last else { return }
        let start = dragStartOrigin ?? currentOrigin(for: newest)
        dragStartOrigin = start
        dragOrigin = CGPoint(x: start.x + translation.width, y: start.y + translation.height)
        layout(animated: false)
    }

    private func finishMovingStack() {
        guard let dragOrigin, let newest = state.cards.last else { return }
        self.dragOrigin = nil
        dragStartOrigin = nil
        settings.quickAccessStackOrigin = clamped(dragOrigin, screen: screen(containing: dragOrigin) ?? newest.targetScreen)
        layout(animated: true)
    }

    private func layout(animated: Bool, placingImmediately newcomer: QuickAccessWindow? = nil) {
        guard let newest = state.cards.last else { return }
        let origin = dragOrigin ?? currentOrigin(for: newest)
        let screen = screen(containing: origin) ?? newest.targetScreen
        let frames = QuickAccessStackLayout.frames(
            cardCount: state.count,
            cardSize: QuickAccessWindow.cardSize,
            topCardOrigin: origin,
            isExpanded: state.isExpanded,
            visibleFrame: screen.visibleFrame
        )
        for (window, frame) in zip(state.cards, frames) {
            window.moveToStackFrame(frame, animated: animated && window !== newcomer)
        }
        updateRoles()
    }

    /// The parked position, or the configured corner of the newest capture's screen,
    /// pulled back on screen in case a display was unplugged or rearranged.
    private func currentOrigin(for newest: QuickAccessWindow) -> CGPoint {
        if let parked = settings.quickAccessStackOrigin, let screen = screen(containing: parked) {
            return clamped(parked, screen: screen)
        }
        let screen = newest.targetScreen
        return QuickAccessStackGeometry.frame(
            position: settings.quickAccessPosition,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            windowSize: QuickAccessWindow.cardSize,
            stackIndex: 0,
            stackCount: 1
        ).origin
    }

    private func clamped(_ origin: CGPoint, screen: NSScreen) -> CGPoint {
        QuickAccessStackLayout.clampedTopCardOrigin(
            origin,
            cardSize: QuickAccessWindow.cardSize,
            cardCount: state.count,
            visibleFrame: screen.visibleFrame
        )
    }

    private func screen(containing origin: CGPoint) -> NSScreen? {
        let cardCenter = CGPoint(
            x: origin.x + QuickAccessWindow.cardSize.width / 2,
            y: origin.y + QuickAccessWindow.cardSize.height / 2
        )
        return NSScreen.screens.first { $0.frame.contains(cardCenter) }
    }

    private func updateRoles() {
        for (index, window) in state.cards.enumerated() {
            window.stackRole.stackCount = state.count
            window.stackRole.isTopCard = index == state.count - 1
            window.stackRole.isExpanded = state.isExpanded
        }
    }

    /// Clicking a card in an expanded row can raise it; collapsing must put the newest back on top.
    private func raiseInPileOrder() {
        state.cards.filter(\.isVisible).forEach { $0.orderFrontRegardless() }
    }
}
