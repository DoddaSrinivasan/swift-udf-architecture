#if os(WASI)
import Observation

/// A handle to a `Store.observe` subscription. Retain it for as long as you want updates.
@MainActor
public final class StoreSubscription {
    private let onCancel: () -> Void
    private var cancelled = false

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }
}

extension Store where State: Observable {
    /// Observe a slice of state, on platforms without a built-in UI observation loop (wasm).
    ///
    /// `onChange` fires when `selector(state)` changes — not for the initial value. Retain the
    /// returned token; drop or `cancel()` it to stop. Re-arming runs on a `Task`, so a Swift
    /// concurrency executor must be installed first (e.g. `JavaScriptEventLoop.installGlobalExecutor()`).
    @discardableResult
    public func observe<Value: Equatable>(
        _ selector: @escaping @MainActor (State) -> Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) -> StoreSubscription {
        let observer = StoreObserver(store: self, selector: selector, onChange: onChange)
        observer.arm()
        return StoreSubscription { observer.stop() }
    }
}

/// Drives one `observe` subscription: re-reads the slice after each change, diffs it, and re-arms.
@MainActor
private final class StoreObserver<State: Observable, Action, Value: Equatable> {
    private let store: Store<State, Action>
    private let selector: @MainActor (State) -> Value
    private let onChange: @MainActor (Value) -> Void
    private var last: Value
    private var stopped = false

    init(
        store: Store<State, Action>,
        selector: @escaping @MainActor (State) -> Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) {
        self.store = store
        self.selector = selector
        self.onChange = onChange
        self.last = selector(store.state)
    }

    func stop() {
        stopped = true
    }

    func arm() {
        guard !stopped else { return }
        withObservationTracking {
            _ = selector(store.state)
        } onChange: { [weak self] in
            // Fires once, in the willSet. Hop to the next tick so we read the settled value.
            Task { @MainActor in
                self?.handleChange()
            }
        }
    }

    private func handleChange() {
        guard !stopped else { return }
        let new = selector(store.state)
        if new != last {
            last = new
            onChange(new)
        }
        arm()
    }
}
#endif
