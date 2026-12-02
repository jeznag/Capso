import Foundation

/// A request from another app on this Mac to mark History captures processed (or back to unprocessed).
///
/// Focus Bear's report form lists Capso's History and lets the user tick screenshots off. It must not
/// write Capso's database itself — Capso owns it — so it posts this as a distributed notification and
/// Capso applies it through its own `HistoryStore`, exactly as the Quick Access hold-to-process does.
///
/// A distributed notification rather than a `capso://` URL: it never launches Capso, never brings it
/// forward, and never raises the Automation URLs prompt, all of which a URL would. Any local process can
/// post one, so the worst it can do is the same reversible tick the user can make themselves.
public struct ExternalProcessedRequest: Equatable, Sendable {
    public static let notificationName = Notification.Name("com.awesomemacapps.capso.setProcessed")
    public static let entryIDsKey = "entryIDs"
    public static let isProcessedKey = "isProcessed"
    /// Generous for one picker's worth of ticks; a bound so a malformed post cannot make Capso fetch
    /// an unbounded list.
    public static let maximumEntryCount = 500

    public let entryIDs: [UUID]
    public let isProcessed: Bool

    public init(entryIDs: [UUID], isProcessed: Bool) {
        self.entryIDs = entryIDs
        self.isProcessed = isProcessed
    }

    /// Reads a posted `userInfo`. Nil when it is not a usable request: missing keys, nothing that
    /// parses as an entry ID, or more IDs than `maximumEntryCount`. Unparseable IDs are skipped.
    public init?(userInfo: [AnyHashable: Any]?) {
        guard let rawIDs = userInfo?[Self.entryIDsKey] as? [String],
              rawIDs.count <= Self.maximumEntryCount,
              let isProcessed = userInfo?[Self.isProcessedKey] as? Bool else { return nil }
        var seen = Set<UUID>()
        let ids = rawIDs.compactMap(UUID.init(uuidString:)).filter { seen.insert($0).inserted }
        guard !ids.isEmpty else { return nil }
        self.init(entryIDs: ids, isProcessed: isProcessed)
    }

    /// What a sender posts. Plist types only — distributed notifications carry nothing else.
    public var userInfo: [String: Any] {
        [Self.entryIDsKey: entryIDs.map(\.uuidString), Self.isProcessedKey: isProcessed]
    }
}
