extension Store {
    /// Waits until no effect started through this store's root is still running.
    @_spi(Testing)
    public func settled() async {
        await store.settled()
    }
}
