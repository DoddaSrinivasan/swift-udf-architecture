import Foundation
import Testing
@testable import UDFArchitecture

private final class ThreadLog {
    var count = 0
    var allOnMainThread = true
}

private enum ThreadAction: Sendable {
    case sendFromBackground
    case increment
}

@MainActor
@Suite struct SendTests {
    @Test func sendingFromTheMainThreadDeliversImmediately() {
        let owner = Log()
        let log = Log()
        let send = Send<String>(store: owner, send: { log.events.append($0) })

        send("a")

        #expect(log.events == ["a"])
    }

    @Test func sendingFromABackgroundThreadDeliversOnTheMainThread() async throws {
        let store = Store<ThreadLog, ThreadAction>(
            initialState: ThreadLog(),
            reducer: Reducer { state, action in
                switch action {
                case .sendFromBackground:
                    return .async { send in
                        await Task.detached { send(.increment) }.value
                    }
                case .increment:
                    state.allOnMainThread = state.allOnMainThread && Thread.isMainThread
                    state.count += 1
                    return .none
                }
            }
        )

        store.send(.sendFromBackground)
        try await waitUntil { store.state.count > 0 }

        #expect(store.state.count == 1)
        #expect(store.state.allOnMainThread)
    }

    @Test func contramapTransformsBeforeDelivering() {
        let owner = Log()
        let log = Log()
        let send = Send<String>(store: owner, send: { log.events.append($0) })

        send.contramap { (number: Int) in "#\(number)" }(7)

        #expect(log.events == ["#7"])
    }
}
