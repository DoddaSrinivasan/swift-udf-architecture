import Observation

@MainActor
@Observable
public final class Store<State, Action> {

    public private(set) var state: State
    
    @ObservationIgnored
    private let reducer: Reducer<State, Action>

    /// Holds tasks for running Effects in a thread-safe container
    @ObservationIgnored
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
        let effect = reducer.reduce(&state, action)

        let sender = Send(store: self, send: { [weak self] action in
            guard let self = self else {
                return
            }
            self.send(action)
        })
        let task = Task {
            await effect.run(sender)
        }
        
        switch effect.owner {
        case .store:
            tasks.store(id: effect.id, task: task)
        case .application:
            break
        }
    }
}
