import Observation

@MainActor
final class RootStore<State, Action> {
    private(set) var state: State
    private let reducer: Reducer<State, Action>
    private let runner = EffectRunner<Action>()

    init(
        initialState: State,
        reducer: Reducer<State, Action>
    ) {
        self.state = initialState
        self.reducer = reducer
    }

    /// Dispatch an action
    func send(_ action: Action) {
        guard let effect = reducer.reduce(state, action) else {
            return
        }
        runner.run(effect, send: makeSend())
    }

    func settled(timeout: Duration) async throws {
        try await runner.settled(timeout: timeout)
    }

    private func makeSend() -> Send<Action> {
        Send { [weak self] action in
            guard let self else {
                assertionFailure(
                    """
                    ⚠️ Action \(action) sent after Store was deallocated.

                    Either a Send was used outside its Effect's task (for example from a
                    Task {} started inside the Effect), or an .application Effect sent
                    after its Store was released.
                    """
                )
                return
            }
            self.send(action)
        }
    }
}

extension RootStore: StoreType {}
