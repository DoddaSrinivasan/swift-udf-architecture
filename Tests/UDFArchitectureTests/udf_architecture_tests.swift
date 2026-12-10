import Foundation
import Testing
@testable import UDFArchitecture

private final class Counter {
    var value = 0
    var setOnMainThread = true
}

private enum Action: Sendable {
    case start
    case increment
}

@MainActor
@Test func effectSendsReachTheStoreOnTheMainThread() async throws {
    let store = Store<Counter, Action>(
        initialState: Counter(),
        reducer: Reducer { state, action in
            switch action {
            case .start:
                return .async { send in
                    await Task.detached { send(.increment) }.value
                }
            case .increment:
                state.setOnMainThread = state.setOnMainThread && Thread.isMainThread
                state.value += 1
                return .none
            }
        }
    )

    store.send(.start)
    while store.state.value == 0 {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(store.state.setOnMainThread)
}
