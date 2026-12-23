import Testing
@testable import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreWaitUntilTests {
    @available(anyAppleOS 26.0, *)
    @Test func returnsTrueOnceTheStateMatches() async {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        gate.fire()
        #expect(await store.waitUntil(timeout: .seconds(1)) { $0.events == ["x:done"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func returnsTrueAtOnceWhenTheStateAlreadyMatches() async {
        let store = makeStore()
        store.send(.record("a"))
        #expect(await store.waitUntil(timeout: .seconds(1)) { $0.events == ["a"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func doesNotWaitForUnrelatedEffects() async {
        let store = makeStore()
        store.send(.run(id: "long", label: "long", gate: Signal()))
        store.send(.emit("hi"))
        #expect(await store.waitUntil(timeout: .seconds(1)) { $0.events == ["hi"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func returnsFalseWhenTheTimeoutPasses() async {
        let store = makeStore()
        let matched = await store.waitUntil(timeout: .milliseconds(10)) { !$0.events.isEmpty }
        #expect(!matched)
    }

    @available(anyAppleOS 26.0, *)
    @Test func withoutATimeoutReturnsTrueOnceTheStateMatches() async {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        gate.fire()
        #expect(await store.waitUntil { $0.events == ["x:done"] })
    }

    @available(anyAppleOS 26.0, *)
    @Test func withoutATimeoutReturnsFalseWhenTheCallingTaskIsCancelled() async {
        let checked = Signal<Void>()
        let store = makeStore()
        let wait = Task {
            await store.waitUntil {
                checked.fire()
                return !$0.events.isEmpty
            }
        }
        // Cancelling before the first check would only cover a wait that never got going.
        _ = await checked.wait()
        wait.cancel()
        #expect(await wait.value == false)
    }
}
