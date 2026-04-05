import Foundation

public struct Reducer<State, Action>: Sendable {
    public let reduce: @MainActor (State, Action) -> Effect<Action>?
    
    public init(
        reduce: @escaping @MainActor (State, Action) -> Effect<Action>?
    ) {
        self.reduce = reduce
    }
}
