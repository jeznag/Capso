import Foundation
import Testing
@testable import SharedKit

@Suite("ExternalProcessedRequest")
struct ExternalProcessedRequestTests {
    @Test("A sender's userInfo reads back as the same request")
    func roundTrips() {
        let request = ExternalProcessedRequest(entryIDs: [UUID(), UUID()], isProcessed: true)
        #expect(ExternalProcessedRequest(userInfo: request.userInfo) == request)
    }

    @Test("Unmarking is carried too")
    func carriesUnprocessed() {
        let id = UUID()
        let parsed = ExternalProcessedRequest(userInfo: [
            ExternalProcessedRequest.entryIDsKey: [id.uuidString],
            ExternalProcessedRequest.isProcessedKey: false,
        ])
        #expect(parsed == ExternalProcessedRequest(entryIDs: [id], isProcessed: false))
    }

    @Test("Bad IDs are skipped and duplicates collapse")
    func skipsBadIDs() {
        let id = UUID()
        let parsed = ExternalProcessedRequest(userInfo: [
            ExternalProcessedRequest.entryIDsKey: ["not-a-uuid", id.uuidString, id.uuidString],
            ExternalProcessedRequest.isProcessedKey: true,
        ])
        #expect(parsed?.entryIDs == [id])
    }

    @Test("Requests that are not usable are rejected")
    func rejectsUnusable() {
        #expect(ExternalProcessedRequest(userInfo: nil) == nil)
        #expect(ExternalProcessedRequest(userInfo: [ExternalProcessedRequest.entryIDsKey: [UUID().uuidString]]) == nil)
        #expect(ExternalProcessedRequest(userInfo: [
            ExternalProcessedRequest.entryIDsKey: ["nope"], ExternalProcessedRequest.isProcessedKey: true,
        ]) == nil)
        let tooMany = (0...ExternalProcessedRequest.maximumEntryCount).map { _ in UUID().uuidString }
        #expect(ExternalProcessedRequest(userInfo: [
            ExternalProcessedRequest.entryIDsKey: tooMany, ExternalProcessedRequest.isProcessedKey: true,
        ]) == nil)
    }
}
