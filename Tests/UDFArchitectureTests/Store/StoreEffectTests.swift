import Testing
@testable import UDFArchitecture

@MainActor
@Suite struct StoreEffectTests {
    @Test func effectSendsActionsBackToTheStore() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", sleep: .milliseconds(10)))
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["x:done"])
    }

    @Test func actionEffectDeliversAfterTheCurrentSendReturns() async throws {
        let store = makeStore()
        store.send(.emit("hi"))
        #expect(store.events.isEmpty)
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["hi"])
    }

    @Test func mappedEffectDeliversParentActions() async throws {
        let store = makeStore()
        store.send(.child(.echo("hello")))
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["child:hello"])
    }
}

@MainActor
@Suite struct EffectReplacementTests {
    @Test func sameIdCancelsTheRunningEffect() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "first", sleep: .seconds(10)))
        store.send(.run(id: "x", label: "second", sleep: .milliseconds(10)))
        try await waitUntil { store.events.count == 2 }
        #expect(Set(store.events) == ["first:cancelled", "second:done"])
    }

    @Test func differentIdsRunSideBySide() async throws {
        let store = makeStore()
        store.send(.run(id: "a", label: "a", sleep: .milliseconds(10)))
        store.send(.run(id: "b", label: "b", sleep: .milliseconds(10)))
        try await waitUntil { store.events.count == 2 }
        #expect(Set(store.events) == ["a:done", "b:done"])
    }

    @Test func effectsWithoutAnIdNeverReplaceEachOther() async throws {
        let store = makeStore()
        store.send(.runUnique(label: "a"))
        store.send(.runUnique(label: "b"))
        try await waitUntil { store.events.count == 2 }
        #expect(Set(store.events) == ["a:done", "b:done"])
    }
}

@MainActor
@Suite struct EffectCancellationTests {
    @Test func cancelStopsTheRunningEffect() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", sleep: .seconds(10)))
        store.send(.cancel(id: "x"))
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["x:cancelled"])
    }

    @Test func cancelLeavesOtherIdsRunning() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", sleep: .milliseconds(50)))
        store.send(.cancel(id: "other"))
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["x:done"])
    }

    @Test func cancelCanRunAReplacement() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", sleep: .seconds(10)))
        store.send(.cancelAndReplace(id: "x", label: "replacement"))
        try await waitUntil { store.events.count == 2 }
        #expect(Set(store.events) == ["x:cancelled", "replacement"])
    }

    @Test func cancelDoesNotReachApplicationOwnedEffects() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x", sleep: .milliseconds(50), owner: .application))
        store.send(.cancel(id: "x"))
        try await waitUntil { !store.events.isEmpty }
        #expect(store.events == ["x:done"])
    }
}

@MainActor
@Suite struct EffectOwnershipTests {
    // These effects never send: sending after the store is freed trips an assertionFailure.
    // A nil owner uses the default.
    private func storeRunningEffect(
        owner: EffectOwner?,
        sleep: Duration,
        probe: Probe
    ) -> Store<Log, LogAction> {
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { _, _ in
                let work: @Sendable (Send<LogAction>) async -> Void = { _ in
                    try? await Task.sleep(for: sleep)
                    probe.wasCancelled = Task.isCancelled
                    probe.finished = true
                }
                guard let owner else { return .async(id: "work", work) }
                return .async(id: "work", owner: owner, work)
            }
        )
        store.send(.record("start"))
        return store
    }

    @Test func releasingTheStoreCancelsEffectsWithTheDefaultOwner() async throws {
        let probe = Probe()
        weak var released: Store<Log, LogAction>?
        do {
            let store = storeRunningEffect(owner: nil, sleep: .seconds(10), probe: probe)
            released = store
            try await Task.sleep(for: .milliseconds(20))
        }
        try await waitUntil { probe.finished }
        #expect(released == nil)
        #expect(probe.wasCancelled)
    }

    @Test func applicationOwnedEffectsOutliveTheStore() async throws {
        let probe = Probe()
        weak var released: Store<Log, LogAction>?
        do {
            let store = storeRunningEffect(owner: .application, sleep: .milliseconds(50), probe: probe)
            released = store
            try await Task.sleep(for: .milliseconds(10))
        }
        try await waitUntil { probe.finished }
        #expect(released == nil)
        #expect(probe.finished)
        #expect(!probe.wasCancelled)
    }
}
