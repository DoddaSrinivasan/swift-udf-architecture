import Foundation

@MainActor
public struct Reducer<State, Action> {
    public let reduce: (State, Action) -> Effect<Action>?
    
    public init(
        reduce: @escaping (State, Action) -> Effect<Action>?
    ) {
        self.reduce = reduce
    }
}
