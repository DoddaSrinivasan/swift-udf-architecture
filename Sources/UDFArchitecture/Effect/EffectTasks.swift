#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
import Foundation
#endif

/// Thread-safe container for storing Effect Tasks and cancel on de-init
final class EffectTasks: Sendable {
    private let identifiedTasksBox: LockedBox<[AnyHashable: Task<Void, Never>]> = LockedBox([:])

    func store<Id: EffectId>(id: Id, task: Task<Void, Never>) {
        let key = AnyHashable(id)
        identifiedTasksBox.withValue { dict in
            dict[key]?.cancel()
            dict[key] = task
        }
    }
    
    func cancel<Id: EffectId>(id: Id) {
        let key = AnyHashable(id)
        identifiedTasksBox.withValue { dict in
            dict[key]?.cancel()
            dict.removeValue(forKey: key)
        }
    }
    
    deinit {
        identifiedTasksBox.withValue { dict in
            dict.values.forEach { $0.cancel() }
            dict.removeAll()
        }
    }
}

/// Simple thread-safe mutable box.
/// WASI wasip1 is single-threaded (one cooperative executor), so the lock is elided there.
final class LockedBox<Value>: @unchecked Sendable {
    private var value: Value
    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
    private let lock = NSRecursiveLock()
    #endif

    init(_ value: Value) { self.value = value }

    func withValue<T>(_ body: (inout Value) -> T) -> T {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
        lock.lock()
        defer { lock.unlock() }
        #endif
        return body(&value)
    }
}

