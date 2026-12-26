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

    // Order stands in for "never leaves the main actor": a hop to the thread pool shuffles it. Apple
    // platforms only, because other executors don't run tasks first-in first-out.
    #if canImport(Darwin)
    @Test func actionEffectsStayOnTheMainActor() async throws {
        let store = makeStore()
        let events = (0..<200).map(String.init)
        for event in events {
            store.send(.emit(event))
        }
        try await store.settled()
        #expect(store.events == events)
    }

    @Test func mappedActionEffectsStayOnTheMainActor() async throws {
        let store = makeStore()
        let events = (0..<200).map(String.init)
        for event in events {
            store.send(.child(.echo(event)))
        }
        try await store.settled()
        #expect(store.events == events.map { "child:\($0)" })
    }

    @Test func wrappedActionEffectsStayOnTheMainActor() async throws {
        let inner = makeLogReducer(outcomes: EffectRecorder())
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { log, action in
                inner.reduce(log, action)?.wrap { run in await run() }
            }
        )
        let events = (0..<200).map(String.init)
        for event in events {
            store.send(.emit(event))
        }
        try await store.settled()
        #expect(store.events == events)
    }
    #endif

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

    @Test func wrappedEffectsRunOffTheMainActor() async {
        let started = Signal<Void>()
        let release = Signal<Void>()
        let finished = DispatchSemaphore(value: 0)
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { _, _ in
                Effect.async { _ in
                    started.fire()
                    _ = await release.wait()
                    finished.signal()
                }
                .wrap { run in await run() }
            }
        )
        store.send(.record("start"))

        _ = await started.wait()
        release.fire()
        #expect(blockUntilSignalled(finished) == .success)
    }
    #endif

    @Test func wrapperStartsOnTheMainActor() async throws {
        let startedOnMainActor = EffectRecorder<Bool>()
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { _, _ in
                Effect.async { _ in }.wrap { run in
                    startedOnMainActor.record(#isolation === MainActor.shared)
                    await run()
                }
            }
        )
        store.send(.record("start"))
        try await store.settled()
        #expect(startedOnMainActor.values == [true])
    }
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

@MainActor
@Suite(.failsInsteadOfHanging) struct EffectWrapTests {
    private enum Context {
        @TaskLocal static var label: String?
    }

    private func makeStore(
        outcomes: EffectRecorder<String>,
        decorate: @escaping @MainActor (LogAction, Effect<LogAction>) -> Effect<LogAction>
    ) -> Store<Log, LogAction> {
        let inner = makeLogReducer(outcomes: outcomes)
        return Store(
            initialState: Log(),
            reducer: Reducer { log, action in
                inner.reduce(log, action).map { decorate(action, $0) }
            }
        )
    }

    private func makeContextStore(
        emit: @escaping @MainActor (String) -> Effect<LogAction>
    ) -> Store<Log, LogAction> {
        Store(
            initialState: Log(),
            reducer: Reducer { log, action in
                switch action {
                case let .emit(event):
                    return emit(event)
                case let .record(event):
                    log.events.append("\(event):\(Context.label ?? "none")")
                    return .none
                default:
                    return .none
                }
            }
        )
    }

    @Test func wrapperSurroundsTheWork() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes) { _, effect in
            effect.wrap { run in
                outcomes.record("before")
                await run()
                outcomes.record("after")
            }
        }
        store.send(.run(id: "x", label: "x"))
        try await store.settled()
        #expect(outcomes.values == ["before", "x:done", "after"])
        #expect(store.events == ["x:done"])
    }

    @Test func lastWrapperAppliedIsOutermost() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes) { _, effect in
            effect
                .wrap { run in
                    outcomes.record("first:before")
                    await run()
                    outcomes.record("first:after")
                }
                .wrap { run in
                    outcomes.record("last:before")
                    await run()
                    outcomes.record("last:after")
                }
        }
        store.send(.run(id: "x", label: "x"))
        try await store.settled()
        #expect(outcomes.values == ["last:before", "first:before", "x:done", "first:after", "last:after"])
    }

    @Test func wrappedEffectIsReplacedByTheSameId() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes) { _, effect in
            effect.wrap { run in await run() }
        }
        store.send(.run(id: "x", label: "first", gate: Signal()))
        store.send(.run(id: "x", label: "second"))
        try await store.settled()
        #expect(Set(outcomes.values) == ["first:cancelled", "second:done"])
        #expect(store.events == ["second:done"])
    }

    @Test func wrappedEffectIsStoppedByCancel() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes) { action, effect in
            if case .cancel = action { return effect }
            return effect.wrap { run in await run() }
        }
        store.send(.run(id: "x", label: "x", gate: Signal()))
        store.send(.cancel(id: "x"))
        try await store.settled()
        #expect(outcomes.values == ["x:cancelled"])
        #expect(store.events.isEmpty)
    }

    @Test func wrappedCancelStopsTheRunningEffectAndRunsItsWrapper() async throws {
        let outcomes = EffectRecorder<String>()
        let store = makeStore(outcomes: outcomes) { action, effect in
            guard case .cancel = action else { return effect }
            return effect.wrap { run in
                await run()
                outcomes.record("wrapper:\(Task.isCancelled ? "cancelled" : "done")")
            }
        }
        store.send(.run(id: "x", label: "x", gate: Signal()))
        store.send(.cancel(id: "x"))
        try await store.settled()
        #expect(outcomes.values.sorted() == ["wrapper:done", "x:cancelled"])
        #expect(store.events.isEmpty)
    }

    @Test func mapKeepsTheWrapper() async throws {
        let outcomes = EffectRecorder<String>()
        let store = Store<Log, LogAction>(
            initialState: Log(),
            reducer: Reducer { log, action in
                guard case let .child(childAction) = action else { return .none }
                return childReducer.reduce(log, childAction)?
                    .wrap { run in
                        outcomes.record("before")
                        await run()
                        outcomes.record("after")
                    }
                    .map { .child($0) }
            }
        )
        store.send(.child(.echo("hello")))
        try await store.settled()
        #expect(outcomes.values == ["before", "after"])
        #expect(store.events == ["child:hello"])
    }

    @Test func taskLocalSetInAWrapperReachesTheReducer() async throws {
        let store = makeContextStore { event in
            Effect.action(.record(event)).wrap { run in
                await Context.$label.withValue("wrapper") { await run() }
            }
        }
        store.send(.emit("hi"))
        try await store.settled()
        #expect(store.events == ["hi:wrapper"])
    }

    @Test func taskLocalSetInAnEffectReachesTheReducer() async throws {
        let store = makeContextStore { event in
            .async { send in
                await Context.$label.withValue("effect") { await send(.record(event)) }
            }
        }
        store.send(.emit("hi"))
        try await store.settled()
        #expect(store.events == ["hi:effect"])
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
