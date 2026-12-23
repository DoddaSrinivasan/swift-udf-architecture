import Foundation
import Observation
import Testing
@testable import UDFArchitecture

@Observable
final class Log {
    var events: [String] = []
}

enum ChildAction: Sendable {
    case say(String)
    case echo(String)
}

enum LogAction: Sendable {
    case record(String)
    case run(id: String, label: String, gate: Signal<Void>? = nil, owner: EffectOwner = .store)
    case runUnique(label: String)
    case cancel(id: String)
    case cancelAndReplace(id: String, label: String)
    case emit(String)
    case relay(String)
    case child(ChildAction)
}

/// An effect body that records whether it ran to completion or was cancelled.
/// It records after sending, so once a test sees the outcome the send was already delivered or dropped.
/// With a gate it stays in flight until the test fires the gate or the effect is cancelled.
func worker(
    _ label: String,
    _ gate: Signal<Void>?,
    _ outcomes: EffectRecorder<String>
) -> @Sendable (Send<LogAction>) async -> Void {
    { send in
        _ = await gate?.wait()
        let outcome = "\(label):\(Task.isCancelled ? "cancelled" : "done")"
        await send(.record(outcome))
        outcomes.record(outcome)
    }
}

let childReducer = Reducer<Log, ChildAction> { log, action in
    switch action {
    case let .say(text):
        log.events.append("child:\(text)")
        return .none
    case let .echo(text):
        return .action(.say(text))
    }
}

func makeLogReducer(outcomes: EffectRecorder<String>) -> Reducer<Log, LogAction> {
    Reducer { log, action in
        switch action {
        case let .record(event):
            log.events.append(event)
            return .none
        case let .run(id, label, gate, owner):
            return .async(id: id, owner: owner, worker(label, gate, outcomes))
        case let .runUnique(label):
            return .async(worker(label, nil, outcomes))
        case let .cancel(id):
            return .cancel(id: id)
        case let .cancelAndReplace(id, label):
            return .cancel(id: id) { send in await send(.record(label)) }
        case let .emit(event):
            return .action(.record(event))
        case let .relay(event):
            return .action(.emit(event))
        case let .child(childAction):
            return childReducer.reduce(log, childAction)?.map { LogAction.child($0) }
        }
    }
}

@MainActor
func makeStore(outcomes: EffectRecorder<String> = EffectRecorder()) -> Store<Log, LogAction> {
    Store(initialState: Log(), reducer: makeLogReducer(outcomes: outcomes))
}

@MainActor
func makeChildStore(of store: Store<Log, LogAction>) -> Store<[String], ChildAction> {
    store.scope(state: { $0.events }, action: { .child($0) })
}

/// A one-shot hand-off between a test and an effect, so neither side sleeps or polls.
struct Signal<Value: Sendable>: Sendable {
    private let stream: AsyncStream<Value>
    private let continuation: AsyncStream<Value>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream()
    }

    func fire(_ value: Value) {
        continuation.yield(value)
        continuation.finish()
    }

    /// `nil` when the waiting task is cancelled before the signal fires.
    func wait() async -> Value? {
        await stream.first { _ in true }
    }
}

extension Signal where Value == Void {
    func fire() {
        fire(())
    }
}

#if os(WASI)
/// A pending sleep stalls WASI's single-threaded executor, so a time limit there would hold every
/// test until it expires.
struct NoTimeLimit: TestTrait, SuiteTrait {}

extension Trait where Self == NoTimeLimit {
    static var failsInsteadOfHanging: Self {
        NoTimeLimit()
    }
}
#else
extension Trait where Self == TimeLimitTrait {
    /// These suites await signals instead of polling, so a lost signal would hang the run, not fail it.
    static var failsInsteadOfHanging: Self {
        .timeLimit(.minutes(1))
    }
}
#endif

#if !os(WASI)
/// Synchronous because `Thread.isMainThread` can't be called from an async context.
nonisolated func isOnMainThread() -> Bool {
    Thread.isMainThread
}
#endif

final class EffectRecorder<Value: Sendable>: Sendable {
    private let box = LockedBox<[Value]>([])

    var values: [Value] {
        box.withValue { $0 }
    }

    func record(_ value: Value) {
        box.withValue { $0.append(value) }
    }
}
