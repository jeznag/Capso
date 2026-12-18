import Testing
@testable import SharedKit

@Suite("QuickAccessStackOverflow")
struct QuickAccessStackOverflowTests {
    @Test("A new stack has no hidden captures")
    func startsEmpty() {
        let overflow = QuickAccessStackOverflow()
        #expect(overflow.hiddenCount == 0)
        #expect(!overflow.hasHiddenCaptures)
    }

    @Test("Every capture pushed off the stack is counted")
    func countsPushedOffCaptures() {
        var overflow = QuickAccessStackOverflow()
        for _ in 0..<18 { overflow.recordPushedOff() }
        #expect(overflow.hiddenCount == 18)
        #expect(overflow.hasHiddenCaptures)
    }

    @Test("Resetting starts the count over")
    func resetClearsCount() {
        var overflow = QuickAccessStackOverflow()
        overflow.recordPushedOff()
        overflow.reset()
        #expect(overflow == QuickAccessStackOverflow())
    }
}
