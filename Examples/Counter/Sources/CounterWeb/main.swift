import JavaScriptKit
import JavaScriptEventLoop
import UDFArchitecture
import CounterFeature

// Swift concurrency has no event loop on WebAssembly until this is installed.
JavaScriptEventLoop.installGlobalExecutor()

// A JSClosure is released as soon as it goes out of scope; an unretained click
// handler would leave a dead button. Hold them for the lifetime of the page.
@MainActor
enum Retained {
    static var handlers: [JSClosure] = []
}

@MainActor
func start() {
    let store = Store(
        initialState: CounterState(),
        reducer: counterReducer
    )

    let document = JSObject.global.document
    let label = document.createElement("h1")
    label.id = "count"
    _ = document.body.appendChild(label)

    func render() {
        label.innerText = .string("\(store.state.count)")
    }

    for (title, action) in [("−", CounterAction.decrement), ("+", CounterAction.increment)] {
        let button = document.createElement("button")
        button.innerText = .string(title)
        let closure = JSClosure { _ in
            store.send(action)
            render()
            return .undefined
        }
        Retained.handlers.append(closure)
        button.onclick = .object(closure)
        _ = document.body.appendChild(button)
    }

    render()
}

// Top-level code in main.swift is already main-actor isolated.
start()
