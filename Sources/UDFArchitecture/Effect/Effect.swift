#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

public typealias EffectId = Hashable & Sendable
public struct Effect<Action>: Sendable {
    public let id: any EffectId
    public let owner: EffectOwner
    public let run: @Sendable (_ send: Send<Action>) async -> Void
    
    public init<Id: EffectId>(
        id: Id,
        owner: EffectOwner,
        run: @Sendable @escaping (_: Send<Action>) async -> Void
    ) {
        self.id = id
        self.owner = owner
        self.run = run
    }
    
    init(
        anyId: any EffectId,
        owner: EffectOwner,
        run: @Sendable @escaping (_: Send<Action>) async -> Void
    ) {
        self.id = anyId
        self.owner = owner
        self.run = run
    }
}

extension Effect {
    public static var none: Effect<Action>? {
        return nil
    }
    
    public static func cancel<Id: EffectId>(
        id: Id,
        _ run: (@Sendable (_ send: Send<Action>) async -> Void)? = nil
    ) -> Effect<Action> {
        Effect(id: id, owner: .store, run: run ?? { _ in })
    }

    public static func async<Id: EffectId>(
        id: Id,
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
        Effect(id: UUID(), owner: .store, run: { send in await send(action) })
    }
    
    public func map<NewAction>(
        _ transform: @escaping @Sendable (Action) -> NewAction
    ) -> Effect<NewAction> {
        Effect<NewAction>(
            anyId: id,
            owner: owner,
            run: { send in
                await run(send.contramap(transform))
            }
        )
    }
}
