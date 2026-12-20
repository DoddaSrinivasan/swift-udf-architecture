#if canImport(Dispatch)
import Dispatch
import Testing
@testable import UDFArchitecture

@Suite struct LockedBoxTests {
    @Test func concurrentWritesAreNotLost() {
        let box = LockedBox(0)

        DispatchQueue.concurrentPerform(iterations: 10_000) { _ in
            box.withValue { $0 += 1 }
        }

        #expect(box.withValue { $0 } == 10_000)
    }
}
#endif
