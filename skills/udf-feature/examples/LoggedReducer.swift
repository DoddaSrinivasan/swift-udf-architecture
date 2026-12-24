import UDFArchitecture

extension Reducer {
    func logged(
        to log: @escaping @Sendable (String) -> Void,
        name: @escaping @Sendable (Action) -> String?
    ) -> Reducer {
        Reducer { state, action in
            guard let name = name(action) else {
                return reduce(state, action)
            }
            log("\(name): received")
            return reduce(state, action)?.wrap { run in
                log("\(name): effect started")
                await run()
                log("\(name): effect \(Task.isCancelled ? "cancelled" : "finished")")
            }
        }
    }
}
