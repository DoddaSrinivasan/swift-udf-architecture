import Observation
import Testing
@testable import UDFArchitecture

@MainActor
@Suite struct StoreTests {
    @Test func sendRunsTheReducerSynchronously() {
        let store = makeStore()
        store.send(.record("a"))
        store.send(.record("b"))
        #expect(store.state.events == ["a", "b"])
    }

    @Test func dynamicMemberLookupReadsCurrentState() {
        let store = makeStore()
        store.send(.record("a"))
        #expect(store.events == ["a"])
    }

    @Test func readersOfStoreStateAreNotifiedOfReducerChanges() {
        let store = makeStore()
        let probe = Probe()
        withObservationTracking {
            _ = store.events
        } onChange: {
            probe.finished = true
        }

        store.send(.record("a"))

        #expect(probe.finished)
    }
}
