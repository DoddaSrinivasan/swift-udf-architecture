# Composing features

## Give a child view its own store

`scope` narrows a store to a child's state and actions. The result has no reducer and runs no effects:
its actions go to the parent's reducer, and the root store runs whatever effect comes back.

```swift
let profileStore: Store<ProfileState, ProfileAction> = store.scope(
    state: { $0.profile },
    action: { .profile($0) }
)
```

The child state can be a value (`store.scope(state: { $0.items.count }, …)`), because a scoped store
only reads it.

## Reuse a child reducer

Scoping alone doesn't run the child's reducer. Call it from the parent's reducer and map its effect:

```swift
func makeAppReducer(api: ProfileAPI) -> Reducer<AppState, AppAction> {
    let profileReducer = makeProfileReducer(api: api)
    return Reducer { state, action in
        switch action {
        case let .profile(profileAction):
            return profileReducer.reduce(state.profile, profileAction)?
                .map { AppAction.profile($0) }
        case .signedOut:
            state.isSignedIn = false
            return .none
        }
    }
}
```

`map` keeps the effect's id and owner. The ids of every composed feature therefore share one root store,
which is why each feature needs its own private enum.

## Decorate a reducer

Logging, tracing and timing apply to many actions. Don't add them to each feature's reducer. Write a
decorator: an extension that takes a reducer and returns a new one. Cover the effect's work with `wrap`:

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

This is [`examples/LoggedReducer.swift`](../examples/LoggedReducer.swift). Apply it where the store is
created: `makeSearchReducer(…).logged(to: log) { … }`.

- Use `wrap`, not a new `.async`. It keeps the effect's id and owner, so replacing and cancelling still
  work.
- Call `run()` once. The code after it also runs when the effect was cancelled; check `Task.isCancelled`
  to tell the two apart.
- A wrapped `.cancel(id:)` still cancels, and its wrapper runs around empty work.
- The wrapper runs on the main actor, before and after `run()`. Keep it light: put heavy work in an
  actor or a `@concurrent` function and `await` it.
- Take an `(Action) -> String?` closure to choose the actions, and return the inner effect untouched for
  `nil`.
- The last decorator applied is the outermost.

## Pass context through effects

A task-local value set around `run()` is visible in the effect's work and in the reducers of the actions it
sends, because a reducer runs in the task that called `send`. Use it to trace every action and effect of a
store, with each action's span parented to the effect that sent it:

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

`Span` and `startSpan` stand for the app's tracing library. The span type has to be `Sendable`.

- Set the value around `reduce` as well as around `run()`, so the reducers and decorators inside see it.
- End the span at once when there is no effect, and in a `defer` when there is one. The `defer` also runs
  when the effect is cancelled, and for a wrapped `.cancel(id:)`.
- Read the parent from the task-local before starting the span. For an action sent by a view it is `nil`.
- A span ends with its own effect. The effects started by the actions it sends run on their own, so a
  child span can end after its parent. The parent is always still open when the child starts.
- A long-lived effect keeps its span open for as long as it runs. Return `nil` from `name` for such an
  action when that isn't wanted.
- Apply the decorator where the store is created. If it decorates a child reducer and the parent drops
  that reducer's effect, the wrapper never runs and the span never ends.
- Don't start a `Task {}` to finish the span or to do the decorator's own work: it loses the context and
  escapes `settled()`.

## Lifetime

A scoped store holds its parent weakly. This is intended: a child must not keep its parent alive.

- Once the parent is gone, the child shows the state it was created with and drops its actions.
- In `store.scope(…).scope(…)`, nothing holds the middle store, so the last one goes inert at once. Keep
  a reference to the middle store for as long as the last one is used.

Don't scope into a collection by index: `scope(state: { $0.items[index] }, …)` traps once the index is
stale. Pass the row its value and a closure that sends the parent's action, or look the item up by id
and handle its absence.

## Features that aren't parent and child

Prefer an explicit channel, in this order:

1. **Stateful service**, usually an actor, for shared long-lived state: auth, downloads, cache.
2. **Event stream** to announce that something happened. A feature listens with a long-lived effect that
   has its own id.
3. **Command service** for write-only work: analytics, logging.
4. **Coordinator**, rarely, for a flow that spans several features.

Inject these through the reducer factory. Don't share one feature's State with another, and don't pass a
store into another feature's reducer.
