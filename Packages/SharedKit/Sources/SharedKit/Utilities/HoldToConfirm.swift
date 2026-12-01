import Foundation

/// A press that only counts once it has been held for `requiredDuration`, so a stray click
/// cannot trigger an action that is awkward to undo (marking a screenshot processed).
public struct HoldToConfirm: Sendable, Equatable {
    /// Long enough that a click alone does not count; 1.5 s felt sluggish for something done often.
    public static let markProcessedDuration: TimeInterval = 0.7

    public let requiredDuration: TimeInterval
    public private(set) var pressStartedAt: Date?

    public init(requiredDuration: TimeInterval = HoldToConfirm.markProcessedDuration) {
        self.requiredDuration = requiredDuration
    }

    public var isPressing: Bool { pressStartedAt != nil }

    /// Starts a press. Key repeat and repeated gesture updates must not restart the clock.
    public mutating func press(at date: Date) {
        guard pressStartedAt == nil else { return }
        pressStartedAt = date
    }

    /// Fraction of the hold completed, from 0 to 1.
    public func progress(at date: Date) -> Double {
        guard let pressStartedAt, requiredDuration > 0 else { return 0 }
        return min(max(date.timeIntervalSince(pressStartedAt) / requiredDuration, 0), 1)
    }

    public func isComplete(at date: Date) -> Bool {
        isPressing && progress(at: date) >= 1
    }

    /// Ends the press. Returns whether it was held long enough to confirm.
    public mutating func release(at date: Date) -> Bool {
        let didComplete = isComplete(at: date)
        pressStartedAt = nil
        return didComplete
    }

    public mutating func cancel() {
        pressStartedAt = nil
    }
}

/// VoiceOver and Switch Control cannot hold a press, so they confirm by activating twice:
/// the first activation arms the action, a second one within `confirmationWindow` performs it.
public struct RepeatToConfirm: Sendable, Equatable {
    public static let defaultConfirmationWindow: TimeInterval = 5

    public let confirmationWindow: TimeInterval
    public private(set) var armedAt: Date?

    public init(confirmationWindow: TimeInterval = RepeatToConfirm.defaultConfirmationWindow) {
        self.confirmationWindow = confirmationWindow
    }

    /// Returns true when this activation confirms; false when it only armed the action.
    public mutating func activate(at date: Date) -> Bool {
        if let armedAt, date.timeIntervalSince(armedAt) <= confirmationWindow {
            self.armedAt = nil
            return true
        }
        armedAt = date
        return false
    }
}
