import Observation

@MainActor
final class ScopedStore<
    ParentState: Observable, State: Observable,
    ParentAction, Action
> {
    private let childState: () -> State
    private let sendToParent: (ParentAction) -> Void
    private let fromChildAction: (Action) -> ParentAction
    private let fallbackState: State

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
//                assertionFailure("⚠️ Accessed ScopedStore state after parent deallocation.")
                return fallbackState
            }
            return toChildState(parent.state)
        }
        self.sendToParent = { [weak parent] action in
            guard let parent else {
//                assertionFailure("⚠️ Sent action to ScopedStore after parent deallocation.")
                return
            }
            parent.send(action)
        }
    }

    var state: State {
        childState()
    }
    
    func send(_ action: Action) {
        sendToParent(fromChildAction(action))
    }
}

extension StoreType {
    @MainActor
    func scope<ChildState, ChildAction>(
        state toChildState: @escaping (State) -> ChildState,
        action fromChildAction: @escaping (ChildAction) -> Action
    ) -> ScopedStore<State, ChildState, Action, ChildAction> {
        ScopedStore(
            parent: self,
            state: toChildState,
            action: fromChildAction
        )
    }
}

extension ScopedStore: StoreType {}
