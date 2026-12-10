import Foundation

/// A capability to send actions to a Store safely.
/// Dropped actions are ignored if the store is deallocated.
/// Actions always reach the store on the main actor, whichever thread the effect sends from.
public struct Send<Action>: @unchecked Sendable {
    private weak var store: AnyObject?
    private let _send: @MainActor (Action) -> Void

    init<StoreType: AnyObject>(
        store: StoreType,
        send: @escaping @MainActor (Action) -> Void
    ) {
        self.store = store
        self._send = send
    }

    init(
        store: AnyObject?,
        send: @escaping @MainActor (Action) -> Void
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
        let delivery = UncheckedDelivery(send: _send, action: action)
        #if os(WASI)
        MainActor.assumeIsolated { delivery.send(delivery.action) }
        #else
        if Thread.isMainThread {
            MainActor.assumeIsolated { delivery.send(delivery.action) }
        } else {
            // Effects run off the main actor. Calling the store from here races its state on iOS
            // and aborts on Android, where the bridged state checks its executor.
            Task { @MainActor in delivery.send(delivery.action) }
        }
        #endif
    }

    public func contramap<NewAction>(
        _ transform: @escaping (NewAction) -> Action
    ) -> Send<NewAction> {
        let transform = UncheckedTransform(transform: transform)
        return Send<NewAction>(
            store: store,
            send: { newAction in
                self._send(transform.transform(newAction))
            }
        )
    }
}

/// Actions need not be Sendable; this one is handed to the main actor and never touched again here.
private struct UncheckedDelivery<Action>: @unchecked Sendable {
    let send: @MainActor (Action) -> Void
    let action: Action
}

/// Only ever called on the main actor, inside the store's send.
private struct UncheckedTransform<Input, Output>: @unchecked Sendable {
    let transform: (Input) -> Output
}
