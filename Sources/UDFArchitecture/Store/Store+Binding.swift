#if canImport(SwiftUI) && !os(Android)
import SwiftUI

extension Store {
    /// A binding that reads `keyPath` from state and sends `action` with each new value.
    ///
    /// The reducer stays the only writer: a value it rejects or adjusts is what the binding reads back.
    public func binding<Value>(
        _ keyPath: KeyPath<State, Value>,
        send action: @escaping (Value) -> Action
    ) -> Binding<Value> {
        Binding(
            get: { self.state[keyPath: keyPath] },
            set: { self.send(action($0)) }
        )
    }
}
#endif
