import Foundation

public typealias EffectId = Hashable & Sendable
public struct Effect<Action>: Sendable {
    public let id: EffectId
    public let owner: EffectOwner
    public let run: @Sendable (_ send: Send<Action>) async -> Void
    
    public init(
        id: EffectId,
        owner: EffectOwner,
        run: @Sendable @escaping (_: Send<Action>) async -> Void
    ) {
        self.id = id
        self.owner = owner
        self.run = run
    }
}

extension Effect {
    public static var none: Effect<Action>? {
        return nil
    }

    public static func async(
        id: EffectId,
        owner: EffectOwner = .store,
        _ run: @escaping @Sendable (_ send: Send<Action>) async -> Void
    ) -> Effect {
        Effect(id: id, owner: owner, run: run)
    }

    public static func async(
        owner: EffectOwner = .store,
        _ run: @escaping @Sendable (_ send: Send<Action>) async -> Void
    ) -> Effect {
        Effect(id: UUID(), owner: owner, run: run)
    }
}
