extension Store {
    /// Waits until no effect started through this store's root is still running, throwing `SettleTimeout` if some still are when `timeout` passes.
    @_spi(Testing)
    public func settled(timeout: Duration = .seconds(1)) async throws {
        try await store.settled(timeout: timeout)
    }
}

/// Thrown by `Store.settled(timeout:)` when effects are still running at the deadline.
@_spi(Testing)
public struct SettleTimeout: Error, CustomStringConvertible {
    public let runningCount: Int
    public let timeout: Duration

    public var description: String {
        "Store did not settle within \(timeout). Effects still running: \(runningCount)."
    }
}
