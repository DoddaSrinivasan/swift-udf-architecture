import Testing
@testable import UDFArchitecture

@MainActor
@Suite struct ScopedStoreTests {
    @Test func childReadsLiveParentState() {
        let store = makeStore()
        let child = makeChildStore(of: store)
        #expect(child.state.isEmpty)

        store.send(.record("a"))

        #expect(child.state == ["a"])
    }

    @Test func childActionsRunTheParentReducer() {
        let store = makeStore()
        let child = makeChildStore(of: store)

        child.send(.say("hi"))

        #expect(store.events == ["child:hi"])
        #expect(child.state == ["child:hi"])
    }

    @Test func childEffectsRunOnTheParentStore() async throws {
        let store = makeStore()
        let child = makeChildStore(of: store)

        child.send(.echo("later"))

        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["child:later"])
    }

    @Test func childStoresCanBeScopedAgain() {
        let store = makeStore()
        let child = makeChildStore(of: store)
        let grandchild: Store<Int, ChildAction> = child.scope(state: { $0.count }, action: { $0 })

        grandchild.send(.say("x"))

        #expect(grandchild.state == 1)
        #expect(store.events == ["child:x"])
    }

    @Test func childDoesNotKeepItsParentAlive() {
        weak var released: Store<Log, LogAction>?
        let child: Store<[String], ChildAction>
        do {
            let store = makeStore()
            released = store
            child = makeChildStore(of: store)
        }

        #expect(released == nil)
        _ = child
    }

    @Test func childOutlivingItsParentFallsBackToItsInitialStateAndDropsActions() {
        let child: Store<[String], ChildAction>
        do {
            let store = makeStore()
            store.send(.record("before scope"))
            child = makeChildStore(of: store)
            store.send(.record("after scope"))
        }

        child.send(.say("ignored"))

        #expect(child.state == ["before scope"])
    }
}
