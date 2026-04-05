import Observation

@MainActor
public protocol StoreType<State, Action>: AnyObject {
    associatedtype State
    associatedtype Action
    
    var state: State { get }
    func send(_ action: Action)
}
