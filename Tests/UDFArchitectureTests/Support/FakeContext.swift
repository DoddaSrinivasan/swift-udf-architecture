// Not `@testable`, so `withContext` can only use what a module outside the library can.
import UDFArchitecture

final class FakeContext: Sendable {
    let name: String
    let parent: FakeContext?
    let startedAfterParentEnded: Bool
    let didEnd = Signal<Void>()
    private let marks = EffectRecorder<Mark>()

    init(name: String, parent: FakeContext?) {
        self.name = name
        self.parent = parent
        startedAfterParentEnded = parent?.ended ?? false
    }

    var path: String {
        guard let parent else { return name }
        return "\(parent.path)/\(name)"
    }

    var ended: Bool {
        marks.values.contains(.ended)
    }

    var cancelled: Bool {
        marks.values.contains(.cancelled)
    }

    func end() {
        marks.record(.ended)
        didEnd.fire()
    }

    func markCancelled() {
        marks.record(.cancelled)
    }

    private enum Mark {
        case ended
        case cancelled
    }
}

struct ContextRecorder: Sendable {
    @TaskLocal static var current: FakeContext?

    private let started = EffectRecorder<FakeContext>()

    var contexts: [FakeContext] {
        started.values
    }

    func start(_ name: String, parent: FakeContext?) -> FakeContext {
        let context = FakeContext(name: name, parent: parent)
        started.record(context)
        return context
    }
}

extension Reducer {
    func withContext(
        _ recorder: ContextRecorder,
        name: @escaping @Sendable (Action) -> String?
    ) -> Reducer {
        Reducer { state, action in
            guard let name = name(action) else {
                return reduce(state, action)
            }
            let context = recorder.start(name, parent: ContextRecorder.current)
            let effect = ContextRecorder.$current.withValue(context) { reduce(state, action) }
            guard let effect else {
                context.end()
                return .none
            }
            return effect.wrap { run in
                defer { context.end() }
                let work = recorder.start("effect.run", parent: context)
                defer { work.end() }
                await ContextRecorder.$current.withValue(work) { await run() }
                if Task.isCancelled {
                    work.markCancelled()
                }
            }
        }
    }
}
