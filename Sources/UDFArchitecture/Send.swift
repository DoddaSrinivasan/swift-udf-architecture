/// A capability to send actions to a Store safely.
/// Dropped actions are ignored if the store is deallocated.
public struct Send<Action>: @unchecked Sendable {
    private weak var store: AnyObject?
    private let _send: (Action) -> Void

    init<StoreType: AnyObject>(
        store: StoreType,
        send: @escaping (Action) -> Void
    ) {
        self.store = store
        self._send = send
    }

    init(
        store: AnyObject?,
        send: @escaping (Action) -> Void
    ) {
        self.store = store
        self._send = send
    }

    public func callAsFunction(_ action: Action) {
        guard store != nil else {
            assertionFailure(
                            """
                            ⚠️ Action \(action) sent after Store was deallocated.

                            This usually means an Effect is still running and did not
                            check for cancellation (Task.isCancelled / Task.checkCancellation()).
                            """
            )
            return
        }
        _send(action)
    }

    public func contramap<NewAction>(
        _ transform: @escaping (NewAction) -> Action
    ) -> Send<NewAction> {
        Send<NewAction>(
            store: store,
            send: { newAction in
                self._send(transform(newAction))
            }
        )
    }
}
