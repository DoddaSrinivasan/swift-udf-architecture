# Working on UDFArchitecture

This file is for changing the library itself. To build an app feature with it, use the skills in
[`skills/`](skills). The [README](README.md) describes the public behaviour and is the reference.

## Build and test

The toolchain is the Swift version pinned in `.swift-version`.

```sh
SKIP_DYNAMIC_LIBRARIES=1 swift test
```

Without `SKIP_DYNAMIC_LIBRARIES=1`, Swift 6.4 rejects Skip's product graph. Don't use `SKIP_BRIDGE=1`
instead: it switches Skip to Android code generation and breaks the host build.

For WebAssembly, with the SDK that matches the toolchain exactly:

```sh
WASM=1 swift test --swift-sdk swift-6.4.0-RELEASE_wasm
```

CI runs the tests on macOS, iOS, Linux, Android and WebAssembly. Code in `Sources/` has to compile on all
of them.

- Gate SwiftUI with `#if canImport(SwiftUI) && !os(Android)`.
- Prefer `FoundationEssentials` over `Foundation` where it is available, to keep the wasm binary small.
- WebAssembly has a single thread, and a sleeping task holds up every other task.

## Intended behaviour

These look like bugs and are not. Don't change them.

- Scoped stores hold their parent weakly. Once it is gone they keep the state from when they were created
  and drop actions.
- `.store` and `.application` effects share one id registry, so either can cancel the other.
- `Store` has no `State: Observable` constraint, because that breaks the Skip build. APIs that need
  observation are extensions with `where State: Observable`.
- An action sent from a cancelled effect is dropped.
- A wrapped `.cancel(id:)` is a run effect with empty work. It replaces the running effect, which cancels
  it, and its wrapper runs. This is what lets a decorator finish what it started for a cancel.
- `send` runs the reducer in the task that called it. Reducer decorators rely on this to pass task-local
  context, so don't add a task hop between the two.

## Decided against

The reasons are in [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md).

- A public `Send` initialiser
- A handle returned from `send`
- Waiting by effect id in tests
- Namespacing effect ids in the library: the private-enum convention covers it

## Tests

- Swift Testing. Suites that wait use `.failsInsteadOfHanging`.
- Drive effects with the `Signal` and `EffectRecorder` fixtures. Don't sleep or poll.
- Wait with `settled()`, or with `waitUntil(timeout:)` when an effect never ends.
- `skills/*/examples` is compiled and run as `SkillExamplesTests`. It uses public and `@_spi(Testing)` API
  only, so it fails when a change breaks what users see. New Markdown under `skills/` goes in that target's
  `exclude` list.

## Changing the public API

Update the README, the skills in `skills/` and their examples in the same change. The version in
`.claude-plugin/plugin.json` matches the library release.

## Style

- Comments explain why, never what. Match the density of the file.
- Doc comments on public declarations only, one line where possible.
