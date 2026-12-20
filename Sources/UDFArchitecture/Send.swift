/// A capability for an effect to send actions back to its store.
public struct Send<Action>: Sendable {
    private let deliver: @MainActor @Sendable (Action) -> Void

    init(_ deliver: @escaping @MainActor @Sendable (Action) -> Void) {
        self.deliver = deliver
    }

    /// Sends an action to the store on the main actor, returning once the reducer has run.
    public func callAsFunction(_ action: sending Action) async {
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
