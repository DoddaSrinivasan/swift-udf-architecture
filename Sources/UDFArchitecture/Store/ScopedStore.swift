import Observation

@MainActor
final class ScopedStore<
    ParentState, State,
    ParentAction, Action
> {
    private let childState: () -> State
    private let sendToParent: (ParentAction) -> Void
    private let fromChildAction: (Action) -> ParentAction
    private let fallbackState: State
    private let settleParent: (Duration) async throws -> Void

    init<ParentStore: StoreType>(
        parent: ParentStore,
        state toChildState: @escaping (ParentState) -> State,
        action fromChildAction: @escaping (Action) -> ParentAction
    ) where ParentStore.State == ParentState, ParentStore.Action == ParentAction {
        self.fromChildAction = fromChildAction
        let fallbackState = toChildState(parent.state)
        self.fallbackState = fallbackState
        self.childState = { [weak parent] in
            guard let parent else {
                return fallbackState
            }
            return toChildState(parent.state)
        }
        self.sendToParent = { [weak parent] action in
            guard let parent else {
                return
            }
            parent.send(action)
        }
        self.settleParent = { [weak parent] timeout in
            try await parent?.settled(timeout: timeout)
        }
    }

    var state: State {
        childState()
    }
    
    func send(_ action: Action) {
        sendToParent(fromChildAction(action))
    }

    func settled(timeout: Duration) async throws {
        try await settleParent(timeout)
    }
}

extension ScopedStore: StoreType {}
