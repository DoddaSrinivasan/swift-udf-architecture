#if canImport(Dispatch)
import Dispatch
#endif
import Testing
@_spi(Testing) @testable import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct StoreEffectTests {
    @Test func effectSendsActionsBackToTheStore() async throws {
        let store = makeStore()
        store.send(.run(id: "x", label: "x"))
        try await store.settled()
        #expect(store.events == ["x:done"])
    }

    @Test func actionEffectDeliversAfterTheCurrentSendReturns() async throws {
        let store = makeStore()
        store.send(.emit("hi"))
        #expect(store.events.isEmpty)
        try await store.settled()
        #expect(store.events == ["hi"])
    }

    @Test func mappedEffectDeliversParentActions() async throws {
        let store = makeStore()
        store.send(.child(.echo("hello")))
        try await store.settled()
        #expect(store.events == ["child:hello"])
    }

    // Without Dispatch (WebAssembly) there is a single thread, so nothing can run off the main actor.
    #if canImport(Dispatch)
    @Test func effectsRunOffTheMainActor() async {
        let started = Signal<Void>()
        let release = Signal<Void>()
        let finished = DispatchSemaphore(value: 0)
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { _, _ in
                .async { _ in
                    started.fire()
                    _ = await release.wait()
                    finished.signal()
                }
            }
        )
        store.send(.record("start"))

        // The effect's task starts on the main actor, so it has to hop off before the block below.
        _ = await started.wait()
        release.fire()
        // Blocks the main actor on purpose: a timeout means the effect needed it to resume.
        #expect(blockUntilSignalled(finished) == .success)
    }
    #endif
}

@MainActor
@Suite(.failsInsteadOfHanging) struct EffectReplacementTests {
    @Test func sameIdCancelsTheRunningEffect() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes)
        store.send(.run(id: "x", label: "first", gate: Signal()))
        store.send(.run(id: "x", label: "second"))
        try await store.settled()
        #expect(Set(outcomes.values) == ["first:cancelled", "second:done"])
        #expect(store.events == ["second:done"])
    }

    @Test func differentIdsRunSideBySide() async throws {
        let store = makeStore()
        store.send(.run(id: "a", label: "a"))
        store.send(.run(id: "b", label: "b"))
        try await store.settled()
        #expect(Set(store.events) == ["a:done", "b:done"])
    }

    @Test func effectsWithoutAnIdNeverReplaceEachOther() async throws {
        let store = makeStore()
        store.send(.runUnique(label: "a"))
        store.send(.runUnique(label: "b"))
        try await store.settled()
        #expect(Set(store.events) == ["a:done", "b:done"])
    }
}

@MainActor
@Suite(.failsInsteadOfHanging) struct EffectCancellationTests {
    @Test func cancelStopsTheRunningEffect() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes)
        store.send(.run(id: "x", label: "x", gate: Signal()))
        store.send(.cancel(id: "x"))
        try await store.settled()
        #expect(outcomes.values == ["x:cancelled"])
        #expect(store.events.isEmpty)
    }

    @Test func cancelLeavesOtherIdsRunning() async throws {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate))
        store.send(.cancel(id: "other"))
        gate.fire()
        try await store.settled()
        #expect(store.events == ["x:done"])
    }

    @Test func cancelDoesNotReachApplicationOwnedEffects() async throws {
        let gate = Signal<Void>()
        let store = makeStore()
        store.send(.run(id: "x", label: "x", gate: gate, owner: .application))
        store.send(.cancel(id: "x"))
        gate.fire()
        try await store.settled()
        #expect(store.events == ["x:done"])
    }
}

// The store is released in these tests, so there is nothing to call `settled()` on: each effect
// reports through a signal instead.
@MainActor
@Suite(.failsInsteadOfHanging) struct EffectOwnershipTests {
    // A nil owner uses the default.
    private func storeRunning(
        owner: EffectOwner?,
        _ work: @escaping @Sendable (Send<LogAction>) async -> Void
    ) -> Store<Log, LogAction> {
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { _, action in
                guard case .emit = action else { return .none }
                guard let owner else { return .async(id: "work", work) }
                return .async(id: "work", owner: owner, work)
            }
        )
        store.send(.emit("start"))
        return store
    }

    @Test func releasingTheStoreCancelsEffectsWithTheDefaultOwner() async {
        let gate = Signal<Void>()
        let wasCancelled = Signal<Bool>()
        weak var released: Store<Log, LogAction>?
        do {
            let store = storeRunning(owner: nil) { _ in
                _ = await gate.wait()
                wasCancelled.fire(Task.isCancelled)
            }
            released = store
        }
        #expect(released == nil)
        #expect(await wasCancelled.wait() == true)
    }

    @Test func storeOwnedEffectsCanSendAfterTheStoreIsReleased() async {
        let gate = Signal<Void>()
        let wasCancelled = Signal<Bool>()
        weak var released: Store<Log, LogAction>?
        do {
            let store = storeRunning(owner: nil) { send in
                _ = await gate.wait()
                await send(.record("late"))
                wasCancelled.fire(Task.isCancelled)
            }
            released = store
        }
        #expect(released == nil)
        #expect(await wasCancelled.wait() == true)
    }

    // This effect never sends: it is not cancelled with its store, so a send after the store is
    // freed trips an assertionFailure.
    @Test func applicationOwnedEffectsOutliveTheStore() async {
        let gate = Signal<Void>()
        let wasCancelled = Signal<Bool>()
        weak var released: Store<Log, LogAction>?
        do {
            let store = storeRunning(owner: .application) { _ in
                _ = await gate.wait()
                wasCancelled.fire(Task.isCancelled)
            }
            released = store
        }
        #expect(released == nil)
        gate.fire()
        #expect(await wasCancelled.wait() == false)
    }
}
