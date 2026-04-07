#if canImport(SwiftUI)
import SwiftUI

public extension Bindable {
    @MainActor
    func bind<State, Action, Subject>(
        _ keyPath: ReferenceWritableKeyPath<State, Subject>
    ) -> Binding<Subject> where Value == Store<State, Action> {
        Binding<Subject>(
            get: { self.wrappedValue.state[keyPath: keyPath] },
            set: { newValue in
                self.wrappedValue.state[keyPath: keyPath] = newValue
            }
        )
    }
}

public extension Binding {
    @MainActor
    func bind<State, Action, Subject>(
        _ keyPath: ReferenceWritableKeyPath<State, Subject>
    ) -> Binding<Subject> where Value == Store<State, Action> {
        Binding<Subject>(
            get: { self.wrappedValue.state[keyPath: keyPath] },
            set: { newValue in
                self.wrappedValue.state[keyPath: keyPath] = newValue
            }
        )
    }
}

#endif
