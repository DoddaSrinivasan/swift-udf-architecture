import JavaScriptKit
import JavaScriptEventLoop
import UDFArchitecture
import CounterFeature

/// The UDF store, exported to JavaScript. The HTML/JS owns the UI and calls in for logic.
///
/// `Store` is `@MainActor`, but `@JS` methods are nonisolated and invoked synchronously from JS.
/// On single-threaded wasip1 the calling thread is the main actor, so bridge with `assumeIsolated`.
@JS class CounterStore {
    private let store: Store<CounterState, CounterAction>
    private var subscription: StoreSubscription?

    @JS init() {
        // `observe`'s continuous callback is delivered via the concurrency executor, which must be
        // installed on wasm or the observation job never drains.
        JavaScriptEventLoop.installGlobalExecutor()
        store = MainActor.assumeIsolated {
            Store(initialState: CounterState(), reducer: counterReducer)
        }
    }

    /// Push model: JS registers a listener, Swift calls it whenever `count` changes.
    @JS public func subscribe(_ listener: @escaping () -> Void) {
        // wasip1 is single-threaded, so hopping the JS callback onto the main actor is race-free.
        nonisolated(unsafe) let listener = listener
        let store = store
        subscription = MainActor.assumeIsolated {
            store.observe({ $0.count }) { _ in listener() }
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
