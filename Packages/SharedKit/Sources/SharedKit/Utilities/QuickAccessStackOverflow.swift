// Packages/SharedKit/Sources/SharedKit/Utilities/QuickAccessStackOverflow.swift

/// Counts the captures the Quick Access stack has pushed off-screen to stay within its size limit.
///
/// The pushed-off captures are still in History; this exists so the stack can say so instead of
/// silently looking like it holds only `maxVisible` screenshots.
public struct QuickAccessStackOverflow: Equatable, Sendable {
    /// Previews kept on-screen at once; the oldest is pushed off when a new capture arrives.
    public static let maxVisible = 5

    public private(set) var hiddenCount = 0

    public init() {}

    public var hasHiddenCaptures: Bool { hiddenCount > 0 }

    public mutating func recordPushedOff() {
        hiddenCount += 1
    }

    /// Call once the stack is empty: a fresh run of captures starts counting from zero.
    public mutating func reset() {
        hiddenCount = 0
    }
}
