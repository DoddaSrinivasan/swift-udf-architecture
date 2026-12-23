import Testing
@_spi(Testing) @testable import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreSettledTests {
    @Test func returnsAtOnceWhenNothingIsRunning() async {
        let store = makeStore()
        store.send(.record("a"))
        await store.settled()
        #expect(store.events == ["a"])
    }

    @Test func waitsForEffectsStartedByFollowUpActions() async {
        let store = makeStore()
        store.send(.relay("x"))
        await store.settled()
        #expect(store.events == ["x"])
    }

    @Test func waitsForEffectsStillInFlight() async {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        #expect(store.events.isEmpty)
        gate.fire()
        await store.settled()
        #expect(store.events == ["x:done"])
    }

    @Test func scopedStoreWaitsOnItsRoot() async {
        let store = makeStore()
        let child = makeChildStore(of: store)
        child.send(.echo("later"))
        await child.settled()
        #expect(child.state == ["child:later"])
    }

    @Test func scopedStoreWithoutAParentReturnsAtOnce() async {
        let child: Store<[String], ChildAction>
        do {
            let store = makeStore()
            child = makeChildStore(of: store)
        }
        await child.settled()
        #expect(child.state.isEmpty)
    }
}

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreWaitUntilTests {
    @available(anyAppleOS 26.0, *)
    @Test func returnsTrueOnceTheStateMatches() async {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        gate.fire()
        #expect(await store.waitUntil { $0.events == ["x:done"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func returnsTrueAtOnceWhenTheStateAlreadyMatches() async {
        let store = makeStore()
        store.send(.record("a"))
        #expect(await store.waitUntil { $0.events == ["a"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func doesNotWaitForUnrelatedEffects() async {
        let store = makeStore()
        store.send(.run(id: "long", label: "long", gate: Signal()))
        store.send(.emit("hi"))
        #expect(await store.waitUntil { $0.events == ["hi"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func returnsFalseWhenTheTimeoutPasses() async {
        let store = makeStore()
        let matched = await store.waitUntil(timeout: .milliseconds(10)) { !$0.events.isEmpty }
        #expect(!matched)
    }
}
