#if os(WASI)
import Testing
@testable import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreObservationTests {
    @Test func reportsChangesButNotTheInitialValue() async {
        let store = makeStore()
        let (counts, continuation) = AsyncStream<Int>.makeStream()
        let subscription = store.observe({ $0.events.count }) { continuation.yield($0) }
        var updates = counts.makeAsyncIterator()

        store.send(.record("a"))
        #expect(await updates.next() == 1)
        store.send(.record("b"))
        #expect(await updates.next() == 2)

        _ = subscription
    }

    // `observe` callbacks are not effects, so nothing reports that none is still on its way. The two
    // tests below wait a fixed time before asserting that no further update arrived.
    @Test func ignoresChangesThatLeaveTheSelectedValueEqual() async throws {
        let store = makeStore()
        let (firsts, continuation) = AsyncStream<String?>.makeStream()
        var firstEvents: [String?] = []
        let subscription = store.observe({ $0.events.first }) {
            firstEvents.append($0)
            continuation.yield($0)
        }
        var updates = firsts.makeAsyncIterator()

        store.send(.record("a"))
        #expect(await updates.next() == "a")
        store.send(.record("b"))
        store.send(.record("c"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(firstEvents == ["a"])
        _ = subscription
    }

    @Test func cancelStopsUpdates() async throws {
        let store = makeStore()
        let (counts, continuation) = AsyncStream<Int>.makeStream()
        var received: [Int] = []
        let subscription = store.observe({ $0.events.count }) {
            received.append($0)
            continuation.yield($0)
        }
        var updates = counts.makeAsyncIterator()

        store.send(.record("a"))
        #expect(await updates.next() == 1)
        subscription.cancel()
        store.send(.record("b"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(received == [1])
    }
}
#endif
