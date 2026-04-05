#if canImport(SwiftUI)
import SwiftUI

@MainActor
public extension Store {
    subscript<Value>(
        binding keyPath: ReferenceWritableKeyPath<State, Value>
    ) -> Binding<Value> {
        Binding(
            get: { self.state[keyPath: keyPath] },
            set: { newValue in
                self.state[keyPath: keyPath] = newValue
            }
        )
    }

    var bindings: StoreBindings<State, Action> {
        StoreBindings(store: self)
    }
}

@MainActor
@dynamicMemberLookup
public struct StoreBindings<State, Action> {
    private let store: Store<State, Action>

    init(store: Store<State, Action>) {
        self.store = store
    }

    public subscript<Value>(dynamicMember keyPath: ReferenceWritableKeyPath<State, Value>) -> Binding<Value> {
        store[binding: keyPath]
    }
}

@MainActor
@propertyWrapper
public struct BindableStore<State, Action> {
    private let store: Store<State, Action>

    public init(wrappedValue: Store<State, Action>) {
        self.store = wrappedValue
    }

    public var wrappedValue: Store<State, Action> {
        store
    }

    public var projectedValue: StoreBindings<State, Action> {
        StoreBindings(store: store)
    }
}
#endif
