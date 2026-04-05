import Observation

@MainActor
public final class RootStore<State, Action>: StoreType {

    public private(set) var state: State
    private let reducer: Reducer<State, Action>
    /// Holds tasks for running Effects in a thread-safe container
    private let tasks = EffectTasks()

    public init(
        initialState: State,
        reducer: Reducer<State, Action>
    ) {
        self.state = initialState
        self.reducer = reducer
    }

    /// Dispatch an action
    public func send(_ action: Action) {
        guard let effect = reducer.reduce(state, action) else {
            return
        }
        run(effect)
    }

    private func run(_ effect: Effect<Action>) {
        let sender = Send(store: self, send: { [weak self] action in
            guard let self = self else {
                return
            }
            self.send(action)
        })
        
        // Remove existing Store task if present
        tasks.remove(id: effect.id)

        let task = Task {
            await effect.run(sender)
            
            // Remove finished effect, if not cancelled
            // We could have cancelled the task above with same Id
            if !Task.isCancelled {
                tasks.remove(id: effect.id)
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
