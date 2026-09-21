import Observation
import UDFArchitecture

/// The counter's state. A reference type so the reducer's by-value mutations persist,
/// and `@Observable` so the SwiftUI frontend re-renders on change.
@Observable
public final class CounterState {
    public var count: Int

    public init(count: Int = 0) {
        self.count = count
    }
}

public enum CounterAction: Sendable {
    case increment
    case decrement
}

/// Synchronous, effect-free reducer shared by every frontend.
public let counterReducer = Reducer<CounterState, CounterAction> { state, action in
    switch action {
    case .increment:
        state.count += 1
    case .decrement:
        state.count -= 1
    }
    return nil
}
