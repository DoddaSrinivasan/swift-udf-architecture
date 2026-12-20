#if os(WASI)
import Testing
@testable import UDFArchitecture

@MainActor
@Suite struct StoreObservationTests {
    @Test func reportsChangesButNotTheInitialValue() async throws {
        let store = makeStore()
        var counts: [Int] = []
        let subscription = store.observe({ $0.events.count }) { counts.append($0) }

        store.send(.record("a"))
        try await waitUntil { counts == [1] }
        store.send(.record("b"))
        try await waitUntil { counts == [1, 2] }

        #expect(counts == [1, 2])
        _ = subscription
    }

    @Test func ignoresChangesThatLeaveTheSelectedValueEqual() async throws {
        let store = makeStore()
        var firstEvents: [String?] = []
        let subscription = store.observe({ $0.events.first }) { firstEvents.append($0) }

        store.send(.record("a"))
        store.send(.record("b"))
        store.send(.record("c"))
        try await waitUntil { !firstEvents.isEmpty }
        try await Task.sleep(for: .milliseconds(50))

        #expect(firstEvents == ["a"])
        _ = subscription
    }

    @Test func cancelStopsUpdates() async throws {
        let store = makeStore()
        var counts: [Int] = []
        let subscription = store.observe({ $0.events.count }) { counts.append($0) }

        store.send(.record("a"))
        try await waitUntil { counts == [1] }
        subscription.cancel()
        store.send(.record("b"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(counts == [1])
    }
}
#endif
