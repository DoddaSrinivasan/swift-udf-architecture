@MainActor
final class EffectRunner<Action> {
    private let tasks = EffectTasks()
    private var runningCount = 0
    private var idleWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextWaiterId = 0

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

    func settled(timeout: Duration) async throws {
        let deadline = ContinuousClock.now + timeout
        // A loop, because an effect can start between a waiter being resumed and it running again.
        while runningCount > 0 {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else {
                throw SettleTimeout(runningCount: runningCount, timeout: timeout)
            }
            await waitForIdle(until: deadline)
        }
    }

    private func waitForIdle(until deadline: ContinuousClock.Instant) async {
        #if os(WASI)
        // A sleeping task stalls WASI's single-threaded executor until it wakes, so a timeout timer
        // would hold up the very effects being waited for. Yield between checks instead.
        await Task.yield()
        #else
        let id = nextWaiterId
        nextWaiterId += 1

        // The timer and the cancellation handler resume the waiter from the main actor, so neither can
        // run before it is stored.
        let timer = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            resumeWaiter(id)
        }
        defer { timer.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { idleWaiters[id] = $0 }
        } onCancel: {
            Task { @MainActor in resumeWaiter(id) }
        }
        #endif
    }

    private func resumeWaiter(_ id: Int) {
        idleWaiters.removeValue(forKey: id)?.resume()
    }

    private func effectFinished() {
        runningCount -= 1
        guard runningCount == 0 else {
            return
        }
        let waiters = idleWaiters
        idleWaiters = [:]
        waiters.values.forEach { $0.resume() }
    }
}
