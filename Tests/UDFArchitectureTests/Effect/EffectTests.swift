import Testing
@testable import UDFArchitecture

@Suite struct EffectTests {
    @Test(arguments: [EffectOwner.store, .application])
    func mapKeepsIdAndOwnerSoReplacementStillWorks(owner: EffectOwner) {
        let effect = Effect<ChildAction>.async(id: "child", owner: owner) { _ in }

        let mapped = effect.map { LogAction.child($0) }

        #expect(AnyHashable(mapped.id) == AnyHashable("child"))
        #expect(mapped.owner == owner)
    }

    @Test func mappedCancelIsStillACancel() {
        let effect = Effect<ChildAction>.cancel(id: "child")

        let mapped = effect.map { LogAction.child($0) }

        #expect(AnyHashable(mapped.id) == AnyHashable("child"))
        guard case .cancel = mapped.operation else {
            Issue.record("Expected a cancel, got \(mapped.operation)")
            return
        }
    }

    @Test func effectsWithoutAnIdGetDistinctIds() {
        let first = Effect<LogAction>.async { _ in }
        let second = Effect<LogAction>.async { _ in }

        #expect(AnyHashable(first.id) != AnyHashable(second.id))
    }
}
