import Testing
@_spi(Testing) @testable import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreSettledTests {
    @Test func returnsAtOnceWhenNothingIsRunning() async throws {
        let store = makeStore()
        store.send(.record("a"))
        try await store.settled()
        #expect(store.events == ["a"])
    }

    @Test func waitsForEffectsStartedByFollowUpActions() async throws {
        let store = makeStore()
        store.send(.relay("x"))
        try await store.settled()
        #expect(store.events == ["x"])
    }

    @Test func waitsForEffectsStillInFlight() async throws {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        #expect(store.events.isEmpty)
        gate.fire()
        try await store.settled()
        #expect(store.events == ["x:done"])
    }

    @Test func scopedStoreWaitsOnItsRoot() async throws {
        let store = makeStore()
        let child = makeChildStore(of: store)
        child.send(.echo("later"))
        try await child.settled()
        #expect(child.state == ["child:later"])
    }

    @Test func scopedStoreWithoutAParentReturnsAtOnce() async throws {
        let child: Store<[String], ChildAction>
        do {
            let store = makeStore()
            child = makeChildStore(of: store)
        }
        try await child.settled()
        #expect(child.state.isEmpty)
    }

    @Test func throwsWhenAnEffectIsStillRunningAtTheTimeout() async {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: Signal()))
        await #expect(throws: SettleTimeout.self) {
            try await store.settled(timeout: .milliseconds(10))
        }
    }

    @Test func settlesNormallyAfterAnEarlierTimeout() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes)
        store.send(.run(id: "x", label: "x", gate: Signal()))
        await #expect(throws: SettleTimeout.self) {
            try await store.settled(timeout: .milliseconds(10))
        }

        store.send(.cancel(id: "x"))
        try await store.settled()
        #expect(outcomes.values == ["x:cancelled"])
    }

    @Test func timeoutErrorSaysHowManyEffectsAreRunning() async throws {
        let store = makeStore()
        store.send(.run(id: "a", label: "a", gate: Signal()))
        store.send(.run(id: "b", label: "b", gate: Signal()))
        let error = await #expect(throws: SettleTimeout.self) {
            try await store.settled(timeout: .milliseconds(10))
        }
        #expect(try #require(error).description.contains("still running: 2"))
    }

    @Test func cancellingTheCallerEndsTheWait() async {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: Signal()))
        // Longer than the suite's time limit, so a wait that ignores cancellation fails the test.
        let wait = Task { try await store.settled(timeout: .seconds(120)) }
        // Lets the wait start, so it is cancelled while parked.
        await Task.yield()
        wait.cancel()
        await #expect(throws: CancellationError.self) {
            try await wait.value
        }
    }
}
