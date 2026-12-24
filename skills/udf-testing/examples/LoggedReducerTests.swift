import Testing
@_spi(Testing) import UDFArchitecture

@MainActor
struct LoggedReducerTests {
    @Test func logsNamedActionsAndTheirEffects() async throws {
        let lines = AsyncStream.makeStream(of: String.self)
        let store = Store(
            initialState: Counter(),
            reducer: counterReducer.logged(to: { lines.continuation.yield($0) }) { action in
                switch action {
                case .incrementLater: "incrementLater"
                case .increment: nil
                }
            }
        )

        store.send(.incrementLater)
        try await store.settled()
        lines.continuation.finish()

        var logged: [String] = []
        for await line in lines.stream {
            logged.append(line)
        }
        #expect(store.count == 1)
        #expect(logged == [
            "incrementLater: received",
            "incrementLater: effect started",
            "incrementLater: effect finished"
        ])
    }
}

private final class Counter {
    var count = 0
}

private enum CounterAction: Sendable {
    case incrementLater
    case increment
}

private let counterReducer = Reducer<Counter, CounterAction> { state, action in
    switch action {
    case .incrementLater:
        return .action(.increment)
    case .increment:
        state.count += 1
        return .none
    }
}
