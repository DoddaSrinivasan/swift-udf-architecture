public enum EffectOwner: Sendable {
    /// Cancelled when Store deinitializes
    case store

    /// Not owned by the Store (handed off)
    case application
}
