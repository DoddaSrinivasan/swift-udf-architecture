import Foundation
import Observation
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
    case run(id: String, label: String, sleep: Duration, owner: EffectOwner = .store)
    case runUnique(label: String)
    case cancel(id: String)
    case cancelAndReplace(id: String, label: String)
    case emit(String)
    case child(ChildAction)
}

/// An effect body that records whether it ran to completion or was cancelled.
/// It records after sending, so once a test sees the outcome the send was already delivered or dropped.
func sleeper(
    _ label: String,
    _ sleep: Duration,
    _ outcomes: EffectRecorder<String>
) -> @Sendable (Send<LogAction>) async -> Void {
    { send in
        try? await Task.sleep(for: sleep)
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
        case let .run(id, label, sleep, owner):
            return .async(id: id, owner: owner, sleeper(label, sleep, outcomes))
        case let .runUnique(label):
            return .async(sleeper(label, .milliseconds(10), outcomes))
        case let .cancel(id):
            return .cancel(id: id)
        case let .cancelAndReplace(id, label):
            return .cancel(id: id) { send in await send(.record(label)) }
        case let .emit(event):
            return .action(.record(event))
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

/// Polls on the main actor so effect deliveries can land between checks.
/// The timeout is generous because cold CI simulators run each test for seconds.
@MainActor
func waitUntil(timeout: Duration = .seconds(30), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
    }
}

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

/// Written from effects running off the main actor; tests read it only after the write completes.
final class Probe: @unchecked Sendable {
    var finished = false
    var wasCancelled = false
}
