# Implementation plan: effect hardening

Follow-up to the architecture review of `main` at `018e4ab`. Four items, **one commit each**, in the
order below. Everything else from the review is in the [Backlog](#backlog) and is out of scope.

**Status:** all four items are implemented on `srini/effect-hardening`, followed by one backlog
item.

| Item | Commit |
| --- | --- |
| 1. A cancelled effect cannot send | `d7afc8e` |
| 2. Test that effects run off the main actor | `bd40714` |
| 3. Split `RootStore.run` by responsibility | `59d6507` |
| 4. Document the effect-id convention | `8052269` |
| Backlog: tests poll real time | "Add deterministic test waits and stop polling in tests" |

The suite passes on macOS (41 tests) and WebAssembly (40 tests). The library compiles for Android.
Tests have not been run on iOS, Linux or Android. The item descriptions below are kept as the
record of what was agreed.

## Ground rules

- Branch off `main`. Commit only when asked, one item per commit, in order.
- Commit message: one short line, at most three bullets, describing only what that commit changes.
- Comments explain why, never what. No doc comments on internal or private declarations. Match each
  file's existing comment density.
- These behaviours are intended. Do not change them:
  - Scoped stores hold their parent weakly and go inert when it is gone.
  - `.store` and `.application` effects share one registry, so an effect starting or finishing
    cancels any registered effect with the same id, whatever its owner.
  - `Store` has no `State: Observable` constraint.
- If a step cannot be done as written, or a new test fails for a reason other than a typo, stop and
  report. Do not bend the test or the design to make it pass.

Verify every item with:

```sh
SKIP_DYNAMIC_LIBRARIES=1 swift test
```

Items 1 and 3 touch code that also builds for wasm. If the SDK is installed, also run:

```sh
WASM=1 swift build --swift-sdk swift-6.4.0-RELEASE_wasm --target UDFArchitecture
```

CI covers iOS, Linux, the Android emulator and wasm once a PR is open.

---

## Item 1: A cancelled effect cannot send

**Problem.** `Send` never checks cancellation. A replaced or cancelled effect that finishes late
still delivers its action to the reducer (stale results), and once the store is gone the same send
hits `assertionFailure` in `RootStore.run`. Checking `Task.isCancelled` in the effect before sending
does not close it, because the cancel can land during the hop to the main actor.

**Change.**

- `Sources/UDFArchitecture/Send.swift`: make the check part of `Send` itself. In `init`, wrap the
  delivery so it returns without delivering when `Task.isCancelled` is true. The wrapper is the
  `@MainActor` closure, so the check runs on the main actor, in the effect's own task. Replacement
  and `.cancel` also run on the main actor, which makes check-then-deliver atomic. Do **not** put
  the check in `callAsFunction` before the `await`: that reopens the gap.
- `contramap` builds its `Send` through the same `init`, so mapped sends get the check too.
- Update the one-line doc comment on `callAsFunction` to say a send from a cancelled task is dropped.
- `Sources/UDFArchitecture/Store/RootStore.swift`: keep the `assertionFailure` for "store gone", but
  it is now reached only when the task is not cancelled. Reword the message: it means a `Send` was
  used outside its effect's task (for example from a `Task {}` started inside the effect) or an
  `.application` effect sent after its store was released.

Known residual, leave it: if the last reference to a store is released off the main actor, there is
a short window where the store is gone but its tasks are not yet cancelled, and a send landing in
that window still asserts.

**Tests.**

- `Tests/UDFArchitectureTests/SendTests.swift`: add a test that a `Send` called from a cancelled
  task delivers nothing. Start a detached task that sleeps long then sends, cancel it, await its
  value, expect the recorder to be empty.
- `Tests/UDFArchitectureTests/Support/Fixtures.swift`: three existing tests observe cancellation
  through a late send (`"x:cancelled"` in `store.events`). That is the behaviour being removed.
  Add a lock-protected recorder the effect can write from any thread (build it on the internal
  `LockedBox`, do not reuse the unsynchronised `Probe`). `sleeper` should compute its outcome
  (`done` or `cancelled`), `await send(.record(...))`, and only then write the same string to the
  recorder. Recording after the send returns means the send has already been delivered or dropped
  by the time a test sees the outcome, so no test needs a fixed sleep to assert absence. The
  reducer has to reach the recorder, so build the fixture reducer per test instead of using one
  global `logReducer`.
- `Tests/UDFArchitectureTests/Store/StoreEffectTests.swift`: update `sameIdCancelsTheRunningEffect`,
  `cancelStopsTheRunningEffect` and `cancelCanRunAReplacement` to wait on the recorder, expect the
  cancelled outcome there, and expect `store.events` to hold **only** the surviving effect's action.
- In `EffectOwnershipTests`, the comment saying these effects never send because it trips an
  assertion is no longer true for store-owned effects. Add a test: a store-owned effect that sends
  after its store is released completes without trapping. Keep the `.application` test send-free.

**Docs.** In `README.md`:

- "Send": add that an action sent from a cancelled effect is dropped, and reword "No resurrection"
  to match the new meaning of the assertion.
- "Concurrency and cancellation": cancellation is still cooperative for the work itself, but a
  cancelled effect can no longer change state.

---

## Item 2: Test that effects run off the main actor

**Problem.** The README promises "Effects run off the main actor". Nothing pins it.

**Change.** Test only, no source change.

- Add a test to `StoreEffectTests` in `Tests/UDFArchitectureTests/Store/StoreEffectTests.swift`.
- `Thread.isMainThread` cannot be called directly from an async context. Add a small synchronous,
  nonisolated helper to `Fixtures.swift` that returns it, and call the helper from the effect body.
- First expect the helper to be `true` inside the `@MainActor` test, so the probe is known to mean
  something on that platform. Then run an effect that records the helper's value (through the
  recorder from item 1) and expect `false`.
- Gate the test with `#if !os(WASI)`: wasip1 is single-threaded, so everything is the main thread.

If this fails on a platform, that is a finding about the library. Stop and report it.

---

## Item 3: Split `RootStore.run` by responsibility

**Problem.** `RootStore.run` builds the `Send`, applies the ownership policy and manages the task
lifecycle. `Effect` doubles as a cancel command: `.cancel(id:)` is a no-op effect that gets
spawned, registered and then removes itself.

**This is a refactor. Behaviour must not change**, including the shared-registry rule above. No
existing test may be edited to make it pass. The public API stays source-compatible.

Target shape:

| Block | File | Owns |
| --- | --- | --- |
| `RootStore` | `Store/RootStore.swift` | State, the reducer, `send`: reduce, then hand the effect to the runner. |
| `EffectRunner` | `Effect/EffectRunner.swift` (new) | Spawning the task, replacement, completion cleanup, the owner switch. Owns the `EffectTasks`. |
| `EffectTasks` | `Effect/EffectTasks.swift` | Storage only. Cancel-on-deinit stays here. |
| `Send` construction | `Store/RootStore.swift` | Weak store plus the released-store diagnostic, in one small private method. |

Details:

- `EffectRunner<Action>` is an internal `@MainActor final class` with one entry point taking the
  effect and its `Send`. `RootStore.send` becomes: reduce, return if nil, call the runner.
- Keep the `Send` construction on `RootStore`: its closure must be `@Sendable`, and `[weak self]`
  on a concrete main-actor class satisfies that where a generic `StoreType` would not.
- The spawned task keeps capturing the registry weakly, and never the runner or the store, so a
  running effect cannot keep the store alive.
- Annotate the task closure `@MainActor` explicitly. It already inherits the main actor, so nothing
  changes at runtime. The registry is only race-free because the completion cleanup runs on the
  main actor, and the annotation makes that a visible requirement. Replace the existing comment's
  wording only as far as needed to say why.
- `EffectTasks`: rename `remove(id:)` to `cancel(id:)`, since it cancels. Completion keeps calling
  it, so a finishing effect still cancels whatever is registered under its id.
- `Effect`: add an internal `enum Operation { case run(work), cancel }` and store it. `.cancel(id:)`
  without a replacement is `.cancel`; everything else, including `.cancel(id:) { … }`, is `.run`.
  `run` stays public as a computed property that returns the work, or a no-op for `.cancel`.
  `map` must preserve the operation.
- The runner handles `.cancel` as a synchronous `cancel(id:)` on the registry and spawns nothing.

**Tests.** The existing suite is the safety net. Add one test in
`Tests/UDFArchitectureTests/Effect/EffectTests.swift` that a mapped `.cancel(id:)` is still a
cancel.

---

## Item 4: Document the effect-id convention

**Problem.** Effect ids live in one registry per root store, and `map` keeps the id. Two features
composed under one root that both use `"load"` cancel each other. Decision: handle this by
convention and documentation, not by namespacing in the library.

**Change.** `README.md` only.

- "Effect": state the convention. Declare ids as a `private enum` per feature instead of strings.
  Say why in two or three sentences: ids are compared across the whole root store, and values of
  different enum types never compare equal, so features cannot collide by accident.
- Cover the case a private enum alone does not: several instances of one feature under the same
  root (list rows). Give the id an associated value that identifies the instance, for example
  `case refresh(Row.ID)`.
- Note that a `private` or `internal` enum is `Sendable` automatically, and a `public` one needs
  the conformance written out.
- "Quick start": replace the `"search"` string id with a private enum case, so the first example
  readers copy follows the convention.
- Check the other places the README mentions ids ("Text input", "Concurrency and cancellation")
  and keep the wording consistent.

Test fixtures keep their string ids.

---

## Backlog

Not part of this plan. Listed so nothing from the review is lost.

- **Awaiting effects outside tests.** `.refreshable` and completion-handler APIs still have no way
  to wait for an effect. A handle returned from `send` is ruled out (see "Decided against"). Any
  design has to leave the choice of what to wait for with the caller.
- **Testing waits, leftovers.**
  - `settled()` has no timeout. A lost signal hangs the test; this repo's suites rely on a
    one-minute Swift Testing time limit, which is off on WebAssembly because its timer stalls the run.
  - Two WebAssembly `observe` tests still wait a fixed 50 ms to assert that no further update
    arrived. Those callbacks are not effects, so `settled()` does not cover them.
  - `waitUntil` needs OS 26 on Apple platforms (`Observations`). On WebAssembly it yields between
    checks instead; that path is unverified for tests hosted in a browser.
  - Run the suite on iOS, Linux and Android. CI does this once a PR is open.
- **Deinit cancels but does not join.** Needs more thought on impact. Candidate: an explicit
  `await store.shutdown()` for teardown and flows such as logout-then-wipe.
- **Warn on string effect ids.** Either a lint rule consumers can adopt, or a debug runtime
  warning. Undecided. The runtime warning needs a warning channel that works on every platform.
- **Optional and collection child state.** `scope(state: { $0.items[i] })` traps on a stale index.
- **Docs versus code.**
  - A struct `State` fails to compile at its first mutation; the README says the mutation is "lost".
  - `Store`'s `@Observable` tracks nothing; the README credits it for SwiftUI updates.
  - `observe` is `@discardableResult`, yet discarding the result cancels the observation.
  - The README says Swift 6.4.0; CI uses 6.4.4 on Linux, Android and wasm.
  - The install snippet tracks `branch: "main"` although tag `0.1.0` exists.
- **Small cleanups.** The internal `StoreType.scope` has no caller, two `assertionFailure` lines
  are commented out in `ScopedStore.swift`, and `.cancel(id:) { … }` duplicates `.async(id:) { … }`.

Decided against:

- **A public `Send` initialiser** for running effects in isolation. Features are tested through a
  `Store` with mocked dependencies.
- **A handle returned from `send`.** It would make the architecture choose between waiting for one
  effect and waiting for the whole chain.
- **Waiting by effect id in tests.** It couples tests to ids, which are an implementation detail of
  the reducer. `waitUntil` on state covers the same need.
