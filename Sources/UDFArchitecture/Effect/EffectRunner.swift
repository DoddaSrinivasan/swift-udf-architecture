@MainActor
final class EffectRunner<Action> {
    private let tasks = EffectTasks()

    func run(_ effect: Effect<Action>, send: Send<Action>) {
        tasks.cancel(id: effect.id)

        guard case let .run(work) = effect.operation else {
            return
        }

        // Weak, so a running effect can't keep the store alive and block its deinit cancellation.
        // On the main actor, so the cleanup can't interleave with another effect being registered.
        let task = Task { @MainActor [weak tasks = self.tasks] in
            await work(send)

            // Remove finished effect, if not cancelled
            // We could have cancelled the task above with same Id
            if !Task.isCancelled {
                tasks?.cancel(id: effect.id)
            }
        }

        switch effect.owner {
        case .store:
            tasks.store(id: effect.id, task: task)
        case .application:
            break
        }
    }
}
