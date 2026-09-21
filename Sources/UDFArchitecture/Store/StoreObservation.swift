#if os(WASI)
import Observation

/// A handle to a `Store.observe` subscription. Retain it for as long as you want updates.
@MainActor
public final class StoreSubscription {
    private let task: Task<Void, Never>

    init(_ task: Task<Void, Never>) {
        self.task = task
    }

    public func cancel() {
        task.cancel()
    }

    deinit {
        task.cancel()
    }
}

extension Store where State: Observable {
    /// Observe a slice of state, on platforms without a built-in UI observation loop (wasm).
    ///
    /// `onChange` fires when `selector(state)` changes — not for the initial value. Retain the
    /// returned token; dropping or `cancel()`ing it stops the stream. Requires an installed Swift
    /// concurrency executor (e.g. `JavaScriptEventLoop.installGlobalExecutor()`).
    @discardableResult
    public func observe<Value: Equatable & Sendable>(
        _ selector: @escaping @MainActor (State) -> Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) -> StoreSubscription {
        let task = Task { @MainActor in
            var last: Value? = selector(self.state)
            for await value in Observations({ selector(self.state) }) {
                if value != last {
                    last = value
                    onChange(value)
                }
            }
        }
        return StoreSubscription(task)
    }
}
#endif
