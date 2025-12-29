public struct Reducer<State, Action> {
    public let reduce: (inout State, Action) -> Effect<Action>?
    
    public init(
        reduce: @escaping (inout State, Action) -> Effect<Action>?
    ) {
        self.reduce = reduce
    }
}
