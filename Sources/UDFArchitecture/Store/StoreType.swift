import Observation

@MainActor
protocol StoreType<State, Action>: AnyObject where State: Observable {
    associatedtype State
    associatedtype Action

    var state: State { get }
    func send(_ action: Action)
}
