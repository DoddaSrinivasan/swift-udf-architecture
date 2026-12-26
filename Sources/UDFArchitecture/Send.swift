/// A capability for an effect to send actions back to its store.
public struct Send<Action>: Sendable {
    private let deliver: @MainActor @Sendable (Action) -> Void

    init(_ deliver: @escaping @MainActor @Sendable (Action) -> Void) {
        // Replacing and cancelling effects also happen on the main actor, so checking here, after the
        // hop, leaves no gap in which a cancel can land before the action is delivered.
        self.deliver = { action in
            guard !Task.isCancelled else { return }
            deliver(action)
        }
    }

    /// Sends an action on the main actor, returning once the reducer has run. Dropped if the task is cancelled.
    public nonisolated(nonsending) func callAsFunction(_ action: sending Action) async {
        // Only saves a cancelled effect the hop: the check in `init` still decides.
        guard !Task.isCancelled else { return }
        await deliver(action)
    }

    public func contramap<NewAction>(
        _ transform: @escaping @Sendable (NewAction) -> Action
    ) -> Send<NewAction> {
        let deliver = deliver
        return Send<NewAction> { newAction in
            deliver(transform(newAction))
        }
    }
}
