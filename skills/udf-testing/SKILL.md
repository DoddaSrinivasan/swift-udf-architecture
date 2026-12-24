---
name: udf-testing
description: Write or fix tests for features built with the UDFArchitecture Swift library (swift-udf-architecture), using a real Store with settled() and waitUntil(timeout:). Use when testing a reducer, reducer decorator, effect, debounce or cancellation in code that imports UDFArchitecture, or when such tests are flaky, hang, sleep, poll, or throw SettleTimeout.
---

# Testing a UDFArchitecture feature

Test through a real `Store` with mocked dependencies: send actions, then assert on state and on what the
mocks received. Don't call the reducer directly or try to run an effect by itself; `Send` has no public
initialiser on purpose.

[`examples/SearchFeatureTests.swift`](examples/SearchFeatureTests.swift) is a complete suite, compiled and
run with the library. Copy its mock and its shape.

## Setup

```swift
import Testing
@testable import SearchFeature   // the feature's module, when its State and reducer are internal
@_spi(Testing) import UDFArchitecture
```

- Without `@_spi(Testing)`, `settled()` doesn't exist. Use it only in test targets.
- Mark the suite `@MainActor`, because `Store` is.
- Give the suite `.timeLimit(.minutes(1))`, so a request the feature never makes fails the test instead of
  hanging it. Leave it off on WASI, where the limit's timer stalls the run.
- Build a new store in each test: `Store(initialState: SearchState(), reducer: makeSearchReducer(…))`.
- If the feature creates its API or its delay inside the reducer, first move them into parameters of a
  reducer factory. Don't work around it with sleeps.

## Shape of a test

1. `store.send(…)`. The reducer has run when it returns, so assert the immediate state here, such as
   `isLoading`.
2. Let the mock answer.
3. `try await store.settled()`.
4. Assert the final state.

The mock decides when an effect continues. That makes the in-flight state observable and removes every
timing guess. Give the mock one stream per kind of request (`nextLoad()`, `nextSave()`).

## Which wait

| Situation | Use |
| --- | --- |
| The effects finish | `try await store.settled()` |
| Something must **not** happen | `try await store.settled()`, then assert it didn't |
| No **extra** request was made | Answer only the expected ones. `settled()` throws if another is waiting |
| An effect never ends (a subscription, polling) | `#expect(await store.waitUntil(timeout: .seconds(1)) { … })` |

**`settled()`** returns once no effect started through the store is running. That includes follow-up
effects, cancelled effects that are still unwinding, and `.application` effects. It throws `SettleTimeout`
after one second by default. On a scoped store it waits for the whole root.

**`waitUntil`** returns a `Bool`, so wrap it in `#expect`. Always pass a timeout in tests: without one, a
condition that never holds hangs the run. It needs an `@Observable` State and OS 26 on Apple platforms, so
mark the test `@available(anyAppleOS 26.0, *)`.

## Testing a reducer decorator

A decorator such as `reducer.logged(…)` (see the `udf-feature` skill) is tested the same way. Decorate a small
reducer, give the decorator a `Sendable` sink that records what it did, send, call `settled()`, then assert.
[`examples/LoggedReducerTests.swift`](examples/LoggedReducerTests.swift) shows it.

- `settled()` also waits for the code a decorator runs after `run()`, so everything is recorded once it
  returns.
- Cover an action with an effect, one without, a `.cancel(id:)`, and an effect that is replaced. A
  decorator has to handle all four.
- For a decorator that passes context, record the task-local inside the test reducer and inside its effect.

## Never

- `Task.sleep` or `Task.yield` loops in a test, or a real delay in an effect under test. Under WebAssembly
  one sleeping task holds up every other test.
- `store.state.x = …` to set up a scenario. Pass a prepared State to `Store(initialState:)`, or send actions.
- Assertions on effect ids. They are private details of the reducer.

## When a test fails

- **`SettleTimeout`**: an effect is still running. Either the mock was never told to answer, or the effect
  never ends. Release the mock, cancel the effect through its action, or use `waitUntil`. Raising the
  timeout is rarely the fix.
- **The time limit is reached**: the test waits for a request the feature never made. Check that the action
  starts the effect, and that a guard in the reducer didn't return early.
- **State didn't change after `settled()`**: the effect was probably cancelled, so its `send` was dropped.
  Look for another effect with the same id.
- **Assertion "sent after Store was deallocated"**: the test released the store too early, or the code sends
  from a `Task {}` inside an effect or from an `.application` effect.
- **Results arrive in a different order**: two effects run side by side. Give them the same id if the newer
  one should win, or compare as a set.

## Worth covering

- The state right after `send`, and after the effect finishes
- Failure, including that loading flags reset
- A newer action replacing work in flight. Answer the newer request first and the older one last;
  otherwise the newer result overwrites the older one and hides the bug.
- Stopping a long-lived effect, then `settled()`, which proves that it ended

Full reference: [Testing in the README](https://github.com/DoddaSrinivasan/swift-udf-architecture#testing).
