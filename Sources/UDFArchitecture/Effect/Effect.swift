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
    
    public static func cancel(
        id: EffectId,
        _ run: (@Sendable (_ send: Send<Action>) async -> Void)? = nil
    ) -> Effect<Action> {
        Effect(id: id, owner: .store, run: run ?? { _ in })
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
    
    public static func action(_ action: Action) -> Effect<Action> where Action: Sendable {
        Effect(id: UUID(), owner: .store, run: { send in send(action) })
    }
    
    public func map<NewAction>(
        _ transform: @escaping @Sendable (Action) -> NewAction
    ) -> Effect<NewAction> {
        Effect<NewAction>(
            id: id,
            owner: owner,
            run: { send in
                await run(send.contramap(transform))
            }
        )
    }
}
