import Observation

extension Store where State: Observable {
    /// Waits until `condition` holds for the state, returning `false` if it still doesn't when the calling task is cancelled or `timeout` passes.
    @available(anyAppleOS 26.0, *)
    @discardableResult
    public func waitUntil(
        timeout: Duration? = nil,
        _ condition: @escaping @MainActor (State) -> Bool
    ) async -> Bool {
        guard !condition(state) else { return true }

        guard let timeout else {
            let didMatch = await observeUntil(condition)
            return didMatch || condition(state)
        }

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
        let matched = Task { await observeUntil(condition) }
        // Unstructured, so a sleep that is slow to notice cancellation can't hold up a wait that matched.
        let timer = Task { @concurrent in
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

    @available(anyAppleOS 26.0, *)
    private func observeUntil(_ condition: @escaping @MainActor (State) -> Bool) async -> Bool {
        for await matches in Observations({ condition(self.state) }) where matches {
            return true
        }
        return false
    }
}
