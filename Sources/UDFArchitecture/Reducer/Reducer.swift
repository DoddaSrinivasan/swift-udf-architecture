import Foundation

public struct Reducer<State, Action>: Sendable {
    // TODO: Check if we can replace State with non-sendable closure.
    // That way, state cannot be modified in the other closure
    public let reduce: @MainActor (State, Action) -> Effect<Action>?
    
    public init(
        reduce: @escaping @MainActor (State, Action) -> Effect<Action>?
    ) {
        self.reduce = reduce
    }
}
