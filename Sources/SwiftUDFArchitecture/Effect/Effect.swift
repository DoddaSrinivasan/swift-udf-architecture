public struct Effect<Action>: Sendable {
    // TODO: Visit this nonisolated(unsafe) part
    public nonisolated(unsafe) let id: AnyHashable?
    public let owner: EffectOwner
    public let run: @Sendable (_ send: Send<Action>) async -> Void
    
    public init(
        id: AnyHashable?,
        owner: EffectOwner,
        run: @Sendable @escaping (_: Send<Action>) async -> Void
    ) {
        self.id = id
        self.owner = owner
        self.run = run
    }
}

extension Effect {
    public static var none: Effect {
        Effect(id: nil, owner: .store) { _ in }
    }

    public static func async(
        id: AnyHashable? = nil,
        owner: EffectOwner = .store,
        _ run: @escaping @Sendable (_ send: Send<Action>) async -> Void
    ) -> Effect {
        Effect(id: id, owner: owner, run: run)
    }
}

