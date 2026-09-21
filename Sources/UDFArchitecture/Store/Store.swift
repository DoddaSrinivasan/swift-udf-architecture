import Observation
#if canImport(SkipFuse)
import SkipFuse
#endif

@dynamicMemberLookup
@Observable
@MainActor
public final class Store<State, Action>: Sendable {
    let store: any StoreType<State, Action>

    public var state: State {
        store.state
    }

    public subscript<T>(
        dynamicMember keyPath: KeyPath<State, T>
    ) -> T {
        store.state[keyPath: keyPath]
    }

    public init(
        initialState: State,
        reducer: Reducer<State, Action>
    ) {
        self.store = RootStore(
            initialState: initialState,
            reducer: reducer
        )
    }

    init<InnerStore: StoreType>(
        store: InnerStore
    ) where InnerStore.State == State, InnerStore.Action == Action {
        self.store = store
    }

    public func send(_ action: Action) {
        store.send(action)
    }

    public func scope<ChildState, ChildAction>(
        state toChildState: @escaping (State) -> ChildState,
        action fromChildAction: @escaping (ChildAction) -> Action
    ) -> Store<ChildState, ChildAction> {
        let scoped = ScopedStore(
            parent: self,
            state: toChildState,
            action: fromChildAction
        )
        return Store<ChildState, ChildAction>(store: scoped)
    }
}

extension Store: StoreType {}
