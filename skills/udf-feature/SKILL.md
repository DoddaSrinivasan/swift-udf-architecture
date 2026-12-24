---
name: udf-feature
description: Build or change features with the UDFArchitecture Swift library (swift-udf-architecture) - State, Action, Reducer, Store, Effect, EffectOwner, Send, scope. Use when code imports UDFArchitecture, or when asked to add a screen, action, async work, debounce, cancellation, binding, child feature, or logging, tracing or another reducer decorator (Effect.wrap) to an app that uses it. For tests, use udf-testing.
---

# Building a feature with UDFArchitecture

State changes only in a reducer, on the main actor. Async work is an `Effect` the reducer returns;
the store runs it and cancels it. Views read the store and send actions.

[`examples/SearchFeature.swift`](examples/SearchFeature.swift) and
[`examples/SearchView.swift`](examples/SearchView.swift) are a complete feature. They are compiled and
tested with the library, so follow them when this text and your memory of the API disagree.

## Order of work

1. **State**: an `@Observable final class`. It must be a class, because the reducer mutates it in place.
2. **Action**: a `Sendable` enum. Name cases after what happened (`queryChanged`, `resultsLoaded`),
   not after what to do.
3. **Effect ids**: a `private enum`, one case per kind of work.
4. **Reducer**: a factory function that takes the feature's dependencies, `makeSearchReducer(api:debounce:)`.
   Inject delays too, or the feature can't be tested without sleeping.
5. **View**: owns the store with `@State`, reads `store.results`, calls `store.send(_:)`.
6. **Tests**: see the `udf-testing` skill.

## Reducer rules

- Synchronous and fast. No `await`, no `Task {}`, no networking, storage, logging or analytics.
  Logging and tracing go in a decorator around the reducer: see "Decorate a reducer" in
  [`references/composition.md`](references/composition.md).
- Returns one effect or `.none`. There is no `merge`. When one action needs two pieces of work, run
  them inside one effect (`async let` or a task group), or have the first effect send an action that
  starts the second.
- Set loading flags in the action that starts the work. `send` is synchronous, so the view and any
  `waitUntil` see the flag at once.
- Reset them on success **and** on failure. An effect that was cancelled can't send, so whoever cancels
  it without a replacement must reset the flag in the same action.

## Effects

| Need | Use |
| --- | --- |
| Restart, debounce or replace earlier **reads** | `.async(id: FeedEffectId.load) { send in … }` |
| Independent work that must never be replaced | `.async { send in … }` |
| Stop running work | `.cancel(id: FeedEffectId.load)` |
| Send a follow-up action | `.action(.reload)` |
| Fire-and-forget work that must outlive the screen | `.async(owner: .application) { _ in … }` |
| Surround an effect's work: log it, time it, pass context | `effect.wrap { run in … await run() … }` |

An effect built in a helper function has the type `Effect<FeedAction>`. The reducer returns an optional of
it, and `.none` is `nil`.

**Loading once**

`onAppear` can fire again, and buttons get tapped twice. When a second run would be wrong, guard on state in
the reducer: `guard !state.isLoading else { return .none }`.

**Saving**

Don't replace a save by id. Cancelling it can't recall a request that already left, so the older save can
still reach the server last. Run one at a time instead: keep an `isSaving` flag, let changes made during a
save only update state, and when the save finishes, save again if state has moved on.

A `.store` save is cancelled when its screen goes away. If it has to finish and report failure, let a service
own the save and have the effect await that service.

**Ids**

- Never use string ids. Ids are compared across the whole root store, so two features that both use
  `"load"` cancel each other. Different enum types never compare equal.
- When several instances of a feature share a root store, such as list rows, put the instance in the
  id: `case refresh(Row.ID)`. The enum then needs `: Hashable`.
- Never use one id for both a `.store` and an `.application` effect.

**Ownership**

- `.store` is the default and nearly always right: the effect is cancelled with its store.
- `.application` effects aren't tracked, so `.cancel` and store deinit don't reach them. Don't send
  from one: if its store is gone by then, debug builds stop at an assertion.

**Inside an effect**

- It runs off the main actor, so everything it captures must be `Sendable`. Read what you need from
  `state` before `.async { … }` and capture the values, never `state` itself.
- Send with `await send(.loaded(value))`. It returns once the reducer has run.
- Never start a `Task {}` in an effect. It escapes cancellation, and its `send` can arrive after the
  store is gone. Use `async let` or a task group.
- Cancellation is cooperative. Sends from a cancelled effect are dropped, so stale results can't land,
  but the work runs on until it checks `Task.isCancelled` or calls something that throws on
  cancellation. A `catch` can send its failure action without checking for cancellation: if the effect
  was cancelled, that send is dropped too.

## SwiftUI rules

- **Never write to `store.state`.** `store.state.query = "x"` compiles, because State is a class, and it
  bypasses the reducer. So do an alias (`let state = store.state`) and `Bindable(store.state)`.
- For toggles, sliders and pickers use the binding helper, which sends an action:
  `Toggle("Alerts", isOn: store.binding(\.alerts, send: FeedAction.alertsToggled))`.
  It isn't available on Android or the web; there, write `Binding(get:set:)` with `store.send` in `set`.
- For a control in a list row, send an action with the row's id from a `Button`, or use
  `Binding(get:set:)`. `store.binding` needs a key path to the value.
- For text, either send every change and debounce in the reducer with a fixed effect id (testable, as in
  the example), or keep an `@State` draft and send when typing pauses.
- Focus, scroll position and sheet state can stay in view `@State` when the feature doesn't need them.
- For `.refreshable`, send the action, then wait on state (OS 26 or later on Apple platforms):
  `await store.waitUntil { !$0.isRefreshing }`.

## Features in their own module

Make the view and the dependency protocol public. State, Action and the reducer factory can stay internal;
tests reach them with `@testable import`.

## Child features and decorators

For `scope`, reusing a child reducer in a parent, and features that need to talk to each other, read
[`references/composition.md`](references/composition.md).

The same file covers decorators: an extension that takes a reducer and returns a new one, for logging,
tracing or anything else that applies to many actions.
[`examples/LoggedReducer.swift`](examples/LoggedReducer.swift) is a compiled one. Apply a decorator where
the store is created, never inside a feature's reducer.

## Before you finish

- [ ] No write to state outside a reducer
- [ ] No `Task {}` in a reducer or an effect
- [ ] Every explicit effect id is a private enum case, with an instance id where instances share a root
- [ ] Saves run one at a time and are never replaced by id
- [ ] Loading flags reset on success, failure and cancellation
- [ ] Dependencies and delays are injected through the reducer factory
- [ ] Logging and tracing are in a reducer decorator, and it uses `wrap`, not a rebuilt `.async`

Full reference: the [README](https://github.com/DoddaSrinivasan/swift-udf-architecture#readme).
