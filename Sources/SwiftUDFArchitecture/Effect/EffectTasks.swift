import Foundation

/// Thread-safe container for storing Effect Tasks and cancel on de-init
@MainActor
final class EffectTasks: Sendable {
    private let identifiedTasksBox: LockedBox<[AnyHashable: Task<Void, Never>]> = LockedBox([:])
    private let tasksBox: LockedBox<[Task<Void, Never>]> = LockedBox([])

    func store(id: AnyHashable?, task: Task<Void, Never>) {
        if let id = id  {
            identifiedTasksBox.withValue { dict in
                dict[id]?.cancel()
                dict[id] = task
            }
            Task { @MainActor [id] in
                await task.value
                self.remove(id: id)
            }
        } else {
            tasksBox.withValue { tasks in
                tasks.append(task)
            }
        }
    }
    
    private func remove(id: AnyHashable) {
        _ = identifiedTasksBox.withValue { dict in
            dict.removeValue(forKey: id)
        }
    }
    
    deinit {
        identifiedTasksBox.withValue { dict in
            dict.values.forEach { $0.cancel() }
            dict.removeAll()
        }
        tasksBox.withValue { tasks in
            tasks.forEach { $0.cancel() }
        }
    }
}

/// Simple thread-safe mutable box
final class LockedBox<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func withValue<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}

