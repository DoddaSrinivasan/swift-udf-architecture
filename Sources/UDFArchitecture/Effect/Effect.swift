#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

public typealias EffectId = Hashable & Sendable
public struct Effect<Action>: Sendable {
    public let id: any EffectId
    public let owner: EffectOwner
    let operation: Operation

    public var run: @Sendable (_ send: Send<Action>) async -> Void { work }

    var work: Work {
        switch operation {
        case let .run(work): work
        case .cancel: { _ in }
        }
    }
    
    public init<Id: EffectId>(
        id: Id,
        owner: EffectOwner,
        run: @Sendable @escaping (_: Send<Action>) async -> Void
    ) {
        self.init(anyId: id, owner: owner, operation: .run(run))
    }
    
    init(
        anyId: any EffectId,
        owner: EffectOwner,
        operation: Operation
    ) {
        self.id = anyId
        self.owner = owner
        self.operation = operation
    }

    // Caller-isolated, so `map` and `wrap` add no hop to the thread pool around main-actor work.
    typealias Work = nonisolated(nonsending) @Sendable (_ send: Send<Action>) async -> Void

    enum Operation: Sendable {
        case run(Work)
        case cancel
    }
}

extension Effect {
    public static var none: Effect<Action>? {
        return nil
    }
    
    public static func cancel<Id: EffectId>(id: Id) -> Effect<Action> {
        Effect(anyId: id, owner: .store, operation: .cancel)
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
        Effect(id: UUID(), owner: .store, run: { @MainActor send in await send(action) })
    }
    
    public func map<NewAction>(
        _ transform: @escaping @Sendable (Action) -> NewAction
    ) -> Effect<NewAction> {
        let newOperation: Effect<NewAction>.Operation = switch operation {
        case let .run(work): .run { send in await work(send.contramap(transform)) }
        case .cancel: .cancel
        }
        return Effect<NewAction>(anyId: id, owner: owner, operation: newOperation)
    }

    /// Surrounds the effect's work with `body`, keeping its id and owner. A wrapped cancel still cancels.
    public func wrap(
        _ body: nonisolated(nonsending) @escaping @Sendable (
            _ run: nonisolated(nonsending) @Sendable () async -> Void
        ) async -> Void
    ) -> Effect {
        let work = work
        return Effect(anyId: id, owner: owner, operation: .run { send in
            await body { await work(send) }
        })
    }
}
