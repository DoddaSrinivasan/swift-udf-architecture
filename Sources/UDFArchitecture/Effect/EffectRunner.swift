@MainActor
final class EffectRunner<Action> {
    private let tasks = EffectTasks()
    private var runningCount = 0
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    func run(_ effect: Effect<Action>, send: Send<Action>) {
        tasks.cancel(id: effect.id)

        guard case let .run(work) = effect.operation else {
            return
        }

        // Counted apart from `tasks`: that registry forgets a replaced effect at once and never holds
        // application-owned ones, but both are still running.
        runningCount += 1

        // Weak, so a running effect can't keep the store alive and block its deinit cancellation.
        // On the main actor, so the cleanup can't interleave with another effect being registered.
        let task = Task { @MainActor [weak self, weak tasks = self.tasks] in
            await work(send)

            // Remove finished effect, if not cancelled
            // We could have cancelled the task above with same Id
            if !Task.isCancelled {
                tasks?.cancel(id: effect.id)
            }
            self?.effectFinished()
        }

        switch effect.owner {
        case .store:
            tasks.store(id: effect.id, task: task)
        case .application:
            break
        }
    }

    func settled() async {
        // A loop, because an effect can start between a waiter being resumed and it running again.
        while runningCount > 0 {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
    }

    private func effectFinished() {
        runningCount -= 1
        guard runningCount == 0 else {
            return
        }
        let waiters = idleWaiters
        idleWaiters = []
        waiters.forEach { $0.resume() }
    }
}
