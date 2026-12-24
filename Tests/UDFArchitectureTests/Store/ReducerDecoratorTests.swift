import Testing
@_spi(Testing) import UDFArchitecture

@MainActor
@Suite(.failsInsteadOfHanging) struct ReducerDecoratorTests {
    private let recorder = ContextRecorder()
    private let seenByWork = EffectRecorder<String?>()

    private var paths: [String] {
        recorder.contexts.map(\.path)
    }

    private func makeDecoratedStore(
        name: @escaping @Sendable (FlowAction) -> String? = { $0.name }
    ) -> Store<FlowState, FlowAction> {
        Store(
            initialState: FlowState(),
            reducer: makeFlowReducer(seenByWork: seenByWork).withContext(recorder, name: name)
        )
    }

    @Test func actionFromOutsideAnEffectGetsARootContext() {
        let store = makeDecoratedStore()
        store.send(.finished)
        store.send(.finished)
        #expect(paths == ["finished", "finished"])
        #expect(store.reducedIn == ["finished", "finished"])
    }

    @Test func actionsSentByEffectsChainOntoTheEffectsContext() async throws {
        let store = makeDecoratedStore()
        store.send(.load())
        try await store.settled()
        #expect(paths == [
            "load",
            "load/effect.run",
            "load/effect.run/loaded",
            "load/effect.run/loaded/effect.run",
            "load/effect.run/loaded/effect.run/finished"
        ])
        #expect(recorder.contexts.allSatisfy { !$0.startedAfterParentEnded })
    }

    // Whatever the effect calls, such as an HTTP client adding a header, reads the same value.
    @Test func currentContextIsReadableInsideTheEffect() async throws {
        let store = makeDecoratedStore()
        store.send(.load())
        try await store.settled()
        #expect(seenByWork.values == ["load/effect.run"])
    }

    @Test func contextEndsAtOnceWithoutAnEffect() {
        let store = makeDecoratedStore()
        store.send(.finished)
        #expect(recorder.contexts.map(\.ended) == [true])
    }

    @Test func contextsStayOpenUntilTheEffectFinishes() async throws {
        let started = Signal<Void>()
        let gate = Signal<Void>()
        let store = makeDecoratedStore()
        store.send(.load(started: started, gate: gate))
        _ = await started.wait()
        #expect(recorder.contexts.map(\.ended) == [false, false])

        gate.fire()
        try await store.settled()
        #expect(recorder.contexts.count == 5)
        #expect(recorder.contexts.allSatisfy { $0.ended && !$0.cancelled })
    }

    @Test func contextEndsWithItsOwnEffectNotTheEffectsItsActionsStart() async throws {
        let started = Signal<Void>()
        let gate = Signal<Void>()
        let store = makeDecoratedStore()
        store.send(.refresh(started: started, gate: gate))
        let refresh = try #require(recorder.contexts.first)
        _ = await started.wait()
        _ = await refresh.didEnd.wait()

        #expect(paths == [
            "refresh",
            "refresh/effect.run",
            "refresh/effect.run/load",
            "refresh/effect.run/load/effect.run"
        ])
        #expect(recorder.contexts.map(\.ended) == [true, true, false, false])

        gate.fire()
        try await store.settled()
        #expect(recorder.contexts.count == 7)
        #expect(recorder.contexts.allSatisfy { $0.ended && !$0.startedAfterParentEnded })
    }

    @Test func cancelEndsItsOwnContextsAndThoseOfTheEffectItStops() async throws {
        let started = Signal<Void>()
        let store = makeDecoratedStore()
        store.send(.load(started: started, gate: Signal()))
        _ = await started.wait()

        store.send(.cancelLoad)
        try await store.settled()

        #expect(paths == ["load", "load/effect.run", "cancelLoad", "cancelLoad/effect.run"])
        #expect(recorder.contexts.allSatisfy { $0.ended })
        #expect(recorder.contexts.filter(\.cancelled).map(\.path) == ["load/effect.run"])
    }

    @Test func replacedEffectEndsItsContextsAsCancelled() async throws {
        let started = Signal<Void>()
        let store = makeDecoratedStore()
        store.send(.load(started: started, gate: Signal()))
        _ = await started.wait()
        let replaced = try #require(recorder.contexts.last)

        store.send(.load())
        try await store.settled()

        #expect(replaced.path == "load/effect.run")
        #expect(recorder.contexts.count == 7)
        #expect(recorder.contexts.allSatisfy { $0.ended })
        #expect(recorder.contexts.filter(\.cancelled).map(ObjectIdentifier.init) == [ObjectIdentifier(replaced)])
    }

    // No await between the sends, so the main actor can't start the first effect before it is replaced.
    @Test func effectReplacedBeforeItStartsStillEndsItsContexts() async throws {
        let store = makeDecoratedStore()
        store.send(.load())
        store.send(.load())
        let replaced = try #require(recorder.contexts.first)
        try await store.settled()

        #expect(recorder.contexts.count == 7)
        #expect(recorder.contexts.allSatisfy { $0.ended })
        let cancelled = recorder.contexts.filter(\.cancelled)
        #expect(cancelled.map(\.path) == ["load/effect.run"])
        #expect(cancelled.first?.parent === replaced)
    }

    @Test func releasingTheStoreEndsTheContextsOfARunningEffect() async throws {
        let started = Signal<Void>()
        weak var released: Store<FlowState, FlowAction>?
        do {
            let store = makeDecoratedStore()
            store.send(.load(started: started, gate: Signal()))
            _ = await started.wait()
            released = store
        }
        #expect(released == nil)
        let load = try #require(recorder.contexts.first)
        _ = await load.didEnd.wait()

        #expect(paths == ["load", "load/effect.run"])
        #expect(recorder.contexts.allSatisfy { $0.ended })
        #expect(recorder.contexts.filter(\.cancelled).map(\.path) == ["load/effect.run"])
    }

    @Test func descendantsOfAnUnnamedActionAttachToTheNearestNamedAncestor() async throws {
        let store = makeDecoratedStore { action in
            if case .loaded = action { return nil }
            return action.name
        }
        store.send(.load())
        try await store.settled()
        #expect(paths == ["load", "load/effect.run", "load/effect.run/finished"])
        #expect(store.reducedIn == ["load", "load/effect.run", "load/effect.run/finished"])
    }

    @Test func innerDecoratorSeesTheOuterOnesContext() {
        let store = Store(
            initialState: FlowState(),
            reducer: makeFlowReducer(seenByWork: seenByWork)
                .withContext(recorder) { "inner.\($0.name)" }
                .withContext(recorder) { "outer.\($0.name)" }
        )
        store.send(.finished)
        #expect(paths == ["outer.finished", "outer.finished/inner.finished"])
        #expect(store.reducedIn == ["outer.finished/inner.finished"])
    }

    @Test func decoratedParentPropagatesThroughAMappedChildAndAScopedStore() async throws {
        let child = makeFlowReducer(seenByWork: seenByWork)
        let store = Store(
            initialState: FlowState(),
            reducer: makeParentReducer(child: child).withContext(recorder) { "parent.\($0.name)" }
        )
        let childStore: Store<FlowState, FlowAction> = store.scope(state: { $0 }, action: { .child($0) })
        childStore.send(.load())
        try await childStore.settled()
        #expect(paths == [
            "parent.load",
            "parent.load/effect.run",
            "parent.load/effect.run/parent.loaded",
            "parent.load/effect.run/parent.loaded/effect.run",
            "parent.load/effect.run/parent.loaded/effect.run/parent.finished"
        ])
        #expect(recorder.contexts.allSatisfy { $0.ended })
    }

    @Test func decoratedChildPropagatesWhenItsParentMapsTheEffect() async throws {
        let child = makeFlowReducer(seenByWork: seenByWork).withContext(recorder) { $0.name }
        let store = Store(initialState: FlowState(), reducer: makeParentReducer(child: child))
        store.send(.child(.load()))
        try await store.settled()
        #expect(paths == [
            "load",
            "load/effect.run",
            "load/effect.run/loaded",
            "load/effect.run/loaded/effect.run",
            "load/effect.run/loaded/effect.run/finished"
        ])
        #expect(recorder.contexts.allSatisfy { $0.ended })
    }
}

private final class FlowState {
    var reducedIn: [String?] = []
}

private enum FlowAction: Sendable {
    case refresh(started: Signal<Void>, gate: Signal<Void>)
    case load(started: Signal<Void>? = nil, gate: Signal<Void>? = nil)
    case loaded
    case finished
    case cancelLoad

    var name: String {
        switch self {
        case .refresh: "refresh"
        case .load: "load"
        case .loaded: "loaded"
        case .finished: "finished"
        case .cancelLoad: "cancelLoad"
        }
    }
}

private enum ParentAction: Sendable {
    case child(FlowAction)

    var name: String {
        switch self {
        case let .child(action): action.name
        }
    }
}

private enum FlowEffectId {
    case load
}

private func makeFlowReducer(seenByWork: EffectRecorder<String?>) -> Reducer<FlowState, FlowAction> {
    Reducer { state, action in
        state.reducedIn.append(ContextRecorder.current?.path)
        switch action {
        case let .refresh(started, gate):
            return .action(.load(started: started, gate: gate))
        case let .load(started, gate):
            return .async(id: FlowEffectId.load) { send in
                seenByWork.record(ContextRecorder.current?.path)
                started?.fire()
                _ = await gate?.wait()
                await send(.loaded)
            }
        case .loaded:
            return .action(.finished)
        case .finished:
            return .none
        case .cancelLoad:
            return .cancel(id: FlowEffectId.load)
        }
    }
}

private func makeParentReducer(
    child: Reducer<FlowState, FlowAction>
) -> Reducer<FlowState, ParentAction> {
    Reducer { state, action in
        switch action {
        case let .child(childAction):
            return child.reduce(state, childAction)?.map { .child($0) }
        }
    }
}
