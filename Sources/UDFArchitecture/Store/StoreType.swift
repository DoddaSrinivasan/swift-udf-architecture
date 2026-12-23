import Observation

@MainActor
protocol StoreType<State, Action>: AnyObject {
    associatedtype State
    associatedtype Action

    var state: State { get }
    func send(_ action: Action)
    func settled(timeout: Duration) async throws
}
