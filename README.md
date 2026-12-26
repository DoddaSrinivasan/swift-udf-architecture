# UDF Architecture

[![CI](https://github.com/DoddaSrinivasan/swift-udf-architecture/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/DoddaSrinivasan/swift-udf-architecture/actions/workflows/ci.yml)
![Swift 6.4](https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&logoColor=white)
![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20macOS%20%7C%20Android%20%7C%20Linux%20%7C%20Wasm-lightgrey)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A small unidirectional data flow (UDF) library for Swift. Concurrency comes first. Side effects are
explicit, have an owner, and can be cancelled. State changes only in a reducer, on the main actor.
Async work runs as an `Effect` that the store owns and cancels.

The same `State` / `Action` / `Reducer` runs on:

- **iOS 17+, macOS 14+, Mac Catalyst 17+** with SwiftUI
- **Android**, through [Skip](https://skip.tools) (Fuse / native mode)
- **The web**, compiled to WebAssembly (see [`Examples/Counter`](Examples/Counter))

## Contents

- [Installation](#installation)
- [Quick start](#quick-start)
- [Core concepts](#core-concepts)
- [SwiftUI](#swiftui)
- [WebAssembly](#webassembly)
- [Concurrency and cancellation](#concurrency-and-cancellation)
- [Testing](#testing)
- [AI skills](#ai-skills)
- [Design](#design)
- [Building from source](#building-from-source)
- [License](#license)

## Installation

Add the package with Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/DoddaSrinivasan/swift-udf-architecture.git", .upToNextMinor(from: "0.2.0"))
],
targets: [
    .target(
        name: "MyFeature",
        dependencies: [
            .product(name: "UDFArchitecture", package: "swift-udf-architecture")
        ]
    )
]
```

## Quick start

A search screen whose results refresh as the user types. Typing again cancels the request that is
still running.

```swift
import Observation
import SwiftUI
import UDFArchitecture

@Observable
final class SearchState {
    var query = ""
    var results: [String] = []
    var isLoading = false
}

enum SearchAction: Sendable {
    case queryChanged(String)
    case resultsLoaded([String])
}

struct SearchAPI: Sendable {
    func search(_ query: String) async -> [String] {
        // Call your backend here.
        []
    }
}

private enum SearchEffectId {
    case search
}

let searchReducer = Reducer<SearchState, SearchAction> { state, action in
    switch action {
    case let .queryChanged(query):
        state.query = query
        state.isLoading = true
        // Same id: a new search cancels and replaces the previous one.
        return .async(id: SearchEffectId.search) { send in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let results = await SearchAPI().search(query)
            await send(.resultsLoaded(results))
        }

    case let .resultsLoaded(results):
        state.results = results
        state.isLoading = false
        return .none
    }
}

struct SearchView: View {
    @State private var store = Store(initialState: SearchState(), reducer: searchReducer)
    @State private var draft = ""

    var body: some View {
        List {
            TextField("Search", text: $draft)
                .onChange(of: draft) { _, query in
                    store.send(.queryChanged(query))
                }
            if store.isLoading {
                ProgressView()
            }
            ForEach(store.results, id: \.self) { Text($0) }
        }
    }
}
```

For a smaller version that runs on SwiftUI and in the browser, see the
[Counter example](Examples/Counter).

## Core concepts

### Store

`Store<State, Action>` holds a feature's state, runs its reducer, and owns its effects.

- It is `@MainActor`. SwiftUI updates when `State` is an `@Observable` class: views read its
  properties through the store, and SwiftUI tracks those reads. The store itself conforms to
  `Observable` so it can be placed in the SwiftUI environment.
- `send(_:)` is the only way in. It runs the reducer right away, on the main actor.
- It starts the effect the reducer returns and keeps track of it.
- When the store is deinitialized, it cancels the effects it owns.
- `@dynamicMemberLookup` forwards reads to state: `store.results` is `store.state.results`.

### Reducer

```swift
Reducer<State, Action> { state, action -> Effect<Action>? in … }
```

A reducer changes state for an action and returns **at most one** effect, or `.none`.

- It runs synchronously on the main actor. Keep it fast and deterministic.
- It contains no async code, never creates a `Task`, and performs no side effects. It *describes*
  async work by returning an `Effect`.
- `State` must be a class, because the reducer mutates it in place through its immutable `state`
  parameter. With a struct, the first mutation does not compile.

Work that applies to many actions, such as logging or tracing, decorates a reducer from outside. See
[Cross-cutting reducers](#cross-cutting-reducers).

### Effect

An `Effect` is a piece of async work. It can perform side effects (networking, persistence,
analytics) and send actions back to the store.

| Constructor | What it does |
| --- | --- |
| `.none` | No effect. |
| `.async(id:owner:_:)` | Runs async work. Starting another effect with the same `id` cancels this one. |
| `.async(owner:_:)` | Runs async work with a unique id, so it never replaces another effect. |
| `.cancel(id:)` | Cancels the store-owned effect with that `id`. To replace it, use `.async(id:)` with the same `id`. |
| `.action(_:)` | Sends one action back to the store, asynchronously. |
| `effect.map(_:)` | Converts an effect's actions, e.g. to embed a child feature's effect in its parent. |
| `effect.wrap(_:)` | Surrounds an effect's work with your own code, e.g. to log or time it. |

`id` is any `Hashable & Sendable` value. `owner` defaults to `.store`. Give each kind of work its
own id, and never reuse one id for both a `.store` and an `.application` effect: they share one
registry, so either can cancel the other.

Declare ids as a `private enum` per feature instead of strings:

```swift
private enum FeedEffectId: Hashable {
    case load
    case refresh(Row.ID)
}
```

Ids are compared across the whole root store, and `map` keeps them, so two features that both use
`"load"` cancel each other. Values of different enum types never compare equal, so features with
their own enum cannot collide by accident.

The enum alone does not separate several instances of one feature under the same root, such as list
rows. Give those ids an associated value that identifies the instance, like `refresh(Row.ID)` above.

A `private` or `internal` enum is `Sendable` automatically when its associated values are. A `public`
one needs the conformance written out.

`wrap` gives your closure the effect's work as `run`, and keeps the effect's id and owner:

```swift
effect.wrap { run in
    let start = ContinuousClock.now
    await run()
    print("took \(ContinuousClock.now - start)")
}
```

The closure is plain Swift concurrency: use `defer`, task-locals or a task group. When the effect is
cancelled the closure still runs to its end, and `Task.isCancelled` is `true` in it. A wrapped
`.cancel(id:)` still cancels the running effect. Its own work is empty, so `run` returns at once and
the code around it runs as usual.

The closure runs on the main actor, before and after `run()`, so keep it light. `run()` goes wherever
the effect's work goes: `.async` work runs off the main actor, and `.action` stays on it. To move a
heavy wrapper off the main actor, mark the closure `@concurrent`: `effect.wrap { @concurrent run in … }`.

### EffectOwner

- **`.store`** (default): the store tracks the effect. It is cancelled when an effect with the same
  `id` starts, or when the store is deinitialized.
- **`.application`**: the store starts the effect and does not track it. Use it rarely, for
  best-effort, fire-and-forget work such as analytics, logging, or writes that must finish. `.cancel`
  and store deinit do not reach these effects.

Even fire-and-forget work is an explicit `Effect`. It is never a bare `Task {}`.

### Send

`Send<Action>` is what an effect uses to send actions back: `await send(.loaded(value))`. It holds
the store weakly.

- **Main-actor delivery.** Awaiting `send` hops to the main actor and returns once the reducer has
  applied the action, so an effect's actions arrive in the order it sends them, on every platform.
  Order between different effects is not guaranteed, `.action` included.
- **Same task.** The reducer runs in the task that called `send`, so it sees the task-local values
  set there.
- **Nothing from a cancelled effect.** An action sent after the effect was cancelled or replaced is
  dropped, so a late result never overwrites a newer one.
- **No resurrection.** If the store has been deallocated, the action is dropped. Debug builds also
  stop at an `assertionFailure` when the sending task was not cancelled. That means a `Send` was used
  outside its effect's task, such as in a `Task {}` started inside the effect, or an `.application`
  effect sent after its store was released.

Views don't use `Send`: they call `store.send(_:)`, which is synchronous because views already run on
the main actor.

### Scoped stores

`scope` gives a child view a `Store` for its part of the parent's state and actions:

```swift
let childStore: Store<ChildState, ChildAction> = store.scope(
    state: { $0.child },
    action: { .child($0) }
)
```

A scoped store has no reducer and runs no effects. It reads its state from the parent and wraps its
actions into parent actions. The parent's reducer handles them, and the root store runs any effects.

A child store holds its parent weakly, so it never keeps the parent alive. Once the parent is gone,
the child shows the state it had when it was created and ignores the actions it is sent. This also
applies to chains: in `store.scope(…).scope(…)`, keep a reference to the middle store for as long
as you use the last one.
To reuse a child reducer, call it from the parent's reducer and `map` the effect it returns into
parent actions.

### Cross-cutting reducers

Logging and tracing apply to many actions and don't belong in a feature's reducer. Write them as a
decorator: an extension that takes a reducer and returns a new one. Use `wrap` to cover the effect
too:

```swift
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
```

```swift
let reducer = makeSearchReducer(api: api)
    .logged(to: { print($0) }) { action in
        switch action {
        case .queryChanged: "queryChanged"
        case .resultsLoaded: nil
        }
    }
```

- **Filtering.** The `name` closure picks what is logged. For `nil`, the inner reducer's effect is
  returned untouched.
- **Chaining.** Decorators stack: in `reducer.logged(…).traced(…)`, the last one applied is the
  outermost.
A decorator can also pass context along. A task-local value set around `run()` is visible in the
effect's work and in the reducers of the actions it sends, because a reducer runs in the task that
called `send`. That is enough to trace every action and effect of a store, with each action's span
parented to the effect that sent it:

```swift
enum Tracing {
    @TaskLocal static var span: Span?
}

extension Reducer {
    func traced(name: @escaping @Sendable (Action) -> String?) -> Reducer {
        Reducer { state, action in
            guard let name = name(action) else {
                return reduce(state, action)
            }
            let span = startSpan(name, parent: Tracing.span)
            let effect = Tracing.$span.withValue(span) { reduce(state, action) }
            guard let effect else {
                span.end()
                return .none
            }
            return effect.wrap { run in
                defer { span.end() }
                await Tracing.$span.withValue(span) { await run() }
            }
        }
    }
}
```

`Span` and `startSpan` stand for your tracing library. The span type has to be `Sendable`.

- The span is current during `reduce`, so the reducers and decorators inside this one see it.
- Without an effect the span ends at once. With one, `defer` ends it when the work finishes or is
  cancelled. That covers `.cancel(id:)` too, whose wrapper runs around empty work.
- A span ends with its own effect. The effects started by the actions it sends run on their own, so
  their spans can end later. The parent is always still open when they start.
- A long-lived effect, such as a subscription, keeps its span open for as long as it runs. Return
  `nil` from `name` for such an action if you don't want that.
- Whatever the effect calls can read the span, such as an HTTP client that adds a trace header for
  your backend.

The library ships no logging or tracing of its own.

## SwiftUI

State changes only in the reducer, so nothing in a view writes to `store.state`. How a control gets
its value to the reducer is up to you. Pick what suits the control.

- **UI state can stay in SwiftUI.** Focus, scroll position, and sheet state are view `@State`.
  If the feature never needs them, they never reach the store.
- **Anything the feature cares about is an action.** Send it with `onChange`, `onSubmit`, a button,
  or a binding helper.

### Toggles, sliders, pickers

On Apple platforms, `binding(_:send:)` gives a control a `Binding` that reads from state and sends an
action when the user changes it:

```swift
Form {
    Toggle("Notifications", isOn: store.binding(\.notifications, send: SettingsAction.notificationsToggled))
    Slider(value: store.binding(\.volume, send: { .volumeChanged($0) }))
}
```

It's a helper and nothing more: the reducer still decides the value. If it rejects or clamps the
change, the control shows what the state actually holds. On Android and the web, where the helper
isn't available, write the same thing inline with `Binding(get:set:)`.

### Text input

Text changes on every keystroke, so keep a local draft and send an action once the user pauses:

```swift
@State private var draft = ""

TextField("Search", text: $draft)
    .task(id: draft) {
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        store.send(.queryChanged(draft))
    }
```

If you want the debounce under unit test, send every change instead (with `binding(_:send:)` or
`onChange`) and debounce in the reducer: an `.async` effect with a fixed id, such as
`SearchEffectId.search`, replaces the previous one on every keystroke, as in the
[quick start](#quick-start).

For SwiftUI to re-render, `State` should be an `@Observable` class. `Store` does not *require*
`State: Observable`, so the same code also transpiles for Android through Skip.

### Waiting for state

Some SwiftUI APIs want to know when work is done. `waitUntil` waits for the state to say so:

```swift
.refreshable {
    store.send(.refresh)
    await store.waitUntil { !$0.isRefreshing }
}
```

- Set the flag in the same action that starts the work. `send` runs the reducer synchronously, so
  the wait never sees the state from before.
- Always reset the flag, including when the effect fails or is cancelled. Otherwise the wait only
  ends when the view goes away.
- Cancelling the wait does not cancel the effect, which the store still owns. SwiftUI cancels a
  `.refreshable` task when the view disappears.
- It needs `State` to be `@Observable`, and OS 26 or later on Apple platforms.

## WebAssembly

The library builds for WASI, where `Store` drives a browser UI. Without SwiftUI there is no render
loop to observe state, so use `observe` instead (WASI only, `State: Observable`):

```swift
JavaScriptEventLoop.installGlobalExecutor()   // observe delivers callbacks through it

let subscription = store.observe({ $0.count }) { count in
    // Update the DOM, or call back into JavaScript.
}
```

- `onChange` runs when the selected value changes, not for the initial value.
- Keep the returned `StoreSubscription`. Releasing it or calling `cancel()` stops updates.

[`Examples/Counter`](Examples/Counter) exports a store to JavaScript with BridgeJS and runs one
reducer in the browser and in SwiftUI.

## Concurrency and cancellation

- **State** changes only on the main actor, inside `send`.
- **Effects** run off the main actor. Everything they capture must be `Sendable`. Services they call
  should be actors, thread-safe, or immutable.
- **Cancellation is cooperative.** Long-running effects must check `Task.isCancelled` or call
  `Task.checkCancellation()`, and return promptly once cancelled. The work runs until it does, but a
  cancelled effect can no longer change state: its actions are dropped.
- **Replacement by id.** Starting an effect cancels the running one with the same `id` first,
  anywhere under the same root store. This gives you debounced search, restarting a request, and
  replacing a polling loop. See [Effect](#effect) for how to declare ids that don't collide.

Effects are tracked in `EffectTasks`, a lock-protected registry of `Task`s. It uses a lock instead
of an actor, so registering a task never suspends. The lock is skipped on single-threaded WASI.

### Talking across features

Prefer explicit channels to implicit ones:

1. **Stateful services**: shared, long-lived state (auth, downloads, cache).
2. **Event streams**: broadcasting that something happened.
3. **Command services**: write-only side effects (analytics, logging).
4. **Coordinators** (rare): explicit flow orchestration.

Long-lived work belongs in actors, services, or application-scoped managers. It does not belong in a
store that might go away.

## Testing

Test a feature through a real `Store`, with its dependencies mocked: send actions, then assert on
state and on what the mocks received. Two waits make that deterministic. `waitUntil` is ordinary API;
`settled()` is for tests only, and exists only in files that import the library like this:

```swift
@_spi(Testing) import UDFArchitecture
```

- **`try await store.settled()`** returns once no effect started through the store is still running.
  That includes effects started by the actions other effects send, cancelled effects that are still
  unwinding, and `.application` effects. After it returns nothing more can arrive, so it is also
  how you assert that something did *not* happen. On a scoped store it waits on the root. It throws
  if effects are still running when its timeout passes: one second by default, or pass your own with
  `settled(timeout:)`.
- **`await store.waitUntil(timeout: .seconds(1)) { $0.results == ["x"] }`** returns `true` once
  state satisfies the condition, or `false` if it still doesn't when `timeout` passes or the calling
  task is cancelled. There is no timeout by default, so pass one in tests: a condition that never
  holds then fails the test instead of hanging it. A passing test never waits on the clock. Use it
  when a long-lived effect keeps the store from settling. It needs `State` to be `@Observable`, and
  OS 26 or later on Apple platforms.

```swift
@Test func searchShowsResults() async throws {
    let api = MockSearchAPI()
    let store = Store(initialState: SearchState(), reducer: makeSearchReducer(api: api))

    store.send(.queryChanged("a"))
    #expect(store.isLoading)        // the reducer ran; the mock has not answered yet

    api.respond(["x"])
    try await store.settled()

    #expect(store.results == ["x"])
    #expect(!store.isLoading)
}
```

Let the mock decide when an effect continues, as `api.respond` does above, instead of sleeping in
the test. Keep real delays out of effects under test too: inject the delay with the other
dependencies. An effect that never ends, such as a subscription, never settles, so `settled()`
fails the test after the timeout instead of hanging it. Cancel the effect before calling `settled()`,
or use `waitUntil`.

Under the WebAssembly test runner a sleeping task holds up every other task until it wakes, so a
sleep anywhere in a test there delays all of them.

## AI skills

Two [Agent Skills](https://agentskills.io) teach coding agents how to use this library:

- [`udf-feature`](skills/udf-feature/SKILL.md): building a feature, effects and ids, SwiftUI, child
  features, and reducer decorators for logging or tracing.
- [`udf-testing`](skills/udf-testing/SKILL.md): testing features and decorators through a real `Store`
  without sleeping.

In Claude Code:

```
/plugin marketplace add DoddaSrinivasan/swift-udf-architecture
/plugin install swift-udf-architecture@swift-udf-architecture
```

For other agents:

```sh
npx skills add DoddaSrinivasan/swift-udf-architecture
```

Their examples are compiled and tested with the library.

## Design

The library doesn't prescribe one way to build a feature. It takes on the parts that are hard to
get right, and leaves the rest to you:

- **Task management.** Storing, cancelling, and replacing tasks is the most error-prone part of async
  UI code. Effects handle it, keyed by id and tied to an owner.
- **Strict concurrency.** The library builds in Swift 6 language mode. State changes on the main
  actor, and effects cross into it only through `Send`.

Everything else, like where view state lives, how text input is debounced, or how features talk to
each other, is your call.

### Goals

- Predictable state management
- Effects that are explicit, have an owner, and cancel predictably
- Simple mental models instead of magic
- Swift Concurrency first (tasks, actors, async/await)
- Works well with SwiftUI without compromising one-way data flow
- Easy to reason about, debug, and test

### Non-goals

- A full application framework
- Global singleton stores
- Writing state from outside the reducer, including through bindings
- Implicit background work
- Abstractions that hide cancellation or ownership
- Replacing Combine or SwiftUI

### Known constraints

These are deliberate tradeoffs:

- A reducer returns at most one effect. `map` exists, but there are no `merge` / `sequence`
  combinators yet.
- Cancellation is enforced at runtime, not at compile time.
- You need a working knowledge of Swift Concurrency.

### Possible future additions

Each of these fits the current model without changing it: effect combinators (`merge`,
`sequence`), structured dependency injection, effect cancellation trees, and debug tooling.

## Building from source

The toolchain is Swift 6.4 (see `.swift-version`).

**Host (macOS):** Swift 6.4's default build system rejects Skip's product graph unless Skip links
dynamically:

```sh
SKIP_DYNAMIC_LIBRARIES=1 swift build
SKIP_DYNAMIC_LIBRARIES=1 swift test
```

`skip export` and `skip checkup` set this up themselves.

**WebAssembly:** the SDK must match the toolchain's exact version. For the 6.4.0 pinned in
`.swift-version`, that is `swift-6.4.0-RELEASE_wasm`.

`WASM=1` drops the skipstone plugin. Without it, SwiftPM generates a `Bundle.module` accessor that
links Foundation and about 40 MB of ICU data into the binary.

```sh
WASM=1 swift build --swift-sdk swift-6.4.0-RELEASE_wasm --target UDFArchitecture
```

## License

MIT. See [LICENSE](LICENSE).
