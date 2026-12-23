import Observation

@MainActor
final class RootStore<State, Action> {
    private(set) var state: State
    private let reducer: Reducer<State, Action>
    /// Holds tasks for running Effects in a thread-safe container
    private let tasks = EffectTasks()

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
        run(effect)
    }

    private func run(_ effect: Effect<Action>) {
        let sender = Send<Action> { [weak self] action in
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
        
        // Remove existing Store task if present
        tasks.remove(id: effect.id)

        // Weak, so a running effect can't keep the store alive and block its deinit cancellation.
        let task = Task { [weak tasks = self.tasks] in
            await effect.run(sender)

            // Remove finished effect, if not cancelled
            // We could have cancelled the task above with same Id
            if !Task.isCancelled {
                tasks?.remove(id: effect.id)
            }
        }

        switch effect.owner {
        case .store:
            tasks.store(id: effect.id, task: task)
        case .application:
            break
        }
    }
}

extension RootStore: StoreType {}
