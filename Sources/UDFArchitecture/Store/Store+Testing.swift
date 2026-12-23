import Observation

extension Store {
    /// Waits until no effect started through this store's root is still running.
    @_spi(Testing)
    public func settled() async {
        await store.settled()
    }
}

extension Store where State: Observable {
    /// Waits until `condition` holds for the state, returning `false` if it still doesn't when `timeout` passes.
    @_spi(Testing)
    @available(anyAppleOS 26.0, *)
    public func waitUntil(
        timeout: Duration = .seconds(1),
        _ condition: @escaping @MainActor (State) -> Bool
    ) async -> Bool {
        #if os(WASI)
        // A sleeping task stalls WASI's single-threaded executor until it wakes, so a timeout timer
        // would hold up the very effects being waited for. Yield between checks instead.
        let deadline = ContinuousClock.now + timeout
        while !condition(state) {
            guard ContinuousClock.now < deadline, !Task.isCancelled else {
                return false
            }
            await Task.yield()
        }
        return true
        #else
        let matched = Task { @MainActor in
            for await matches in Observations({ condition(self.state) }) where matches {
                return true
            }
            return false
        }
        // Unstructured, so a sleep that is slow to notice cancellation can't hold up a wait that matched.
        let timer = Task {
            try? await Task.sleep(for: timeout)
            matched.cancel()
        }
        defer { timer.cancel() }

        let didMatch = await withTaskCancellationHandler {
            await matched.value
        } onCancel: {
            matched.cancel()
        }
        return didMatch || condition(state)
        #endif
    }
}
