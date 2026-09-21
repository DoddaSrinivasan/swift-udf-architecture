import JavaScriptKit
import UDFArchitecture
import CounterFeature

/// The UDF store, exported to JavaScript. The HTML/JS owns the UI and calls in for logic.
///
/// `Store` is `@MainActor`, but `@JS` methods are nonisolated and invoked synchronously from JS.
/// On single-threaded wasip1 the calling thread is the main actor, so bridge with `assumeIsolated`.
@JS class CounterStore {
    private let store: Store<CounterState, CounterAction>

    @JS init() {
        store = MainActor.assumeIsolated {
            Store(initialState: CounterState(), reducer: counterReducer)
        }
    }

    // `store` is Sendable, so capture it (not `self`) into the main-actor closure.
    @JS public func increment() {
        let store = store
        MainActor.assumeIsolated { store.send(.increment) }
    }

    @JS public func decrement() {
        let store = store
        MainActor.assumeIsolated { store.send(.decrement) }
    }

    @JS public func value() -> Int {
        let store = store
        return MainActor.assumeIsolated { store.state.count }
    }
}
