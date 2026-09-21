#if os(WASI)
import Observation

/// A handle to a `Store.observe` subscription. Retain it for as long as you want updates.
@MainActor
public final class StoreSubscription {
    private var token: ObservationTracking.Token?

    init(_ token: consuming ObservationTracking.Token) {
        self.token = consume token
    }

    /// Destroying the token ends the observation.
    public func cancel() {
        token = nil
    }
}

/// Main-actor box so the `@Sendable` observation callback can hold mutable dedup state.
@MainActor
private final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

extension Store where State: Observable {
    /// Observe a slice of state, on platforms without a built-in UI observation loop (wasm).
    ///
    /// `onChange` fires when `selector(state)` changes — not for the initial value. Retain the
    /// returned token; dropping or `cancel()`ing it stops the stream. The callback is delivered via
    /// the concurrency executor, so one must be installed (e.g. `JavaScriptEventLoop.installGlobalExecutor()`).
    @discardableResult
    public func observe<Value: Equatable & Sendable>(
        _ selector: @escaping @MainActor (State) -> Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) -> StoreSubscription {
        let last = Box(selector(state))
        let token = withContinuousObservation(options: .didSet) { _ in
            let new = selector(self.state)
            if new != last.value {
                last.value = new
                onChange(new)
            }
        }
        return StoreSubscription(token)
    }
}
#endif
