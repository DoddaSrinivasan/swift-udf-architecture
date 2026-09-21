# Architecture Overview

## Building

Toolchain: Swift 6.4 (`.swift-version`). On Swift 6.4 the default Swift Build system rejects Skip's
product graph (`SkipLib`/`SkipUnit` statically linked by two bridge products), so build the host
package with Skip's dynamic-library gate:

```sh
SKIP_DYNAMIC_LIBRARIES=1 swift build
```

`skip export` / `skip checkup` handle this themselves. The WebAssembly build needs no flag (Skip is
platform-excluded): `swift build --swift-sdk swift-6.4.0-RELEASE_wasm --target UDFArchitecture`.

## Goals

- Predictable state management
- Explicit ownership of side effects (async work)
- Predictable cancellation semantics
- Strong mental models over magic
- Swift Concurrency–first (Tasks, actors, async/await)
- SwiftUI-friendly without compromising UDF
- Easy to reason about, debug, and test

## Non-Goals

- A full framework
- Global singleton stores
- Implicit background work
- “Just works” abstractions that hide cancellations, ownerships
- Replacing Combine or SwiftUI

---

# Core Building Blocks


## **Store**

### **Responsibilities**

- Owns application or feature state

- Applies actions synchronously via a reducer

- Starts and manages Effect tasks

- Cancels owned effects on deinitialization


### **Guarantees**

- All state mutation happens on `MainActor`

- `send(_:)` is the only entry point for actions

- Effects never mutate state directly

***

## **Reducer**

### **Responsibilities**

- Synchronously mutate state

- Decide which Effect (if any) should run

- Contain **no async code**

### **Key Rules**

- Reducers must be fast and deterministic

- Reducers must not start `Task {}` directly

- Reducers do not perform side effects

Reducers describe _what should happen_, not _how it happens_.

***

## **Effect**

### **What is an Effect?**

An Effect represents **asynchronous work** that can:

- Perform side effects (networking, persistence, analytics)

- Send actions back to the Store

- Be cancelled based on ownership rules


### **Effect Properties**

- `id`: Used for cancellation and replacement

- `owner`: Defines ownership

- `run`: Async function receiving `Send<Action>

***

## **EffectOwner**

There are two types of owners:

### `.store`
- Effect is owned by the Store

- Cancelled automatically when:

  - A new Effect with the same ID is started

  - The Store is deinitialized

This is the **default and recommended** ownership.

### `.application`

- Effect is intentionally not owned by the Store

- Fire-and-forget style work

- Used sparingly (e.g. analytics, logging, best-effort writes)

Even “fire-and-forget” effects are still explicit Effects — never raw `Task {}` calls.

***

## **Send\<Action>**

### **What is Send?**

`Send` is a **capability**, not a guarantee.

It allows Effects to:

- Dispatch actions safely

- Avoid retaining the Store

- Detect incorrect usage

### **Behavior**

- If the Store is alive → action is dispatched

- If the Store is deallocated → action is dropped and an assertion fires

### **Why this matters**

- Surfaces missing cancellation checks

- Prevents accidental state resurrection

- Makes async bugs visible during development

***

## **EffectTasks**

EffectTasks is a thread-safe container for Task references.

### **Responsibilities**

- Store running Effect `Task`s

- Cancel tasks by ID

- Cancel all tasks on deinit


### **Design Notes**

- Uses locking (`LockedBox`) instead of actors

- This avoids unnecessary suspension points

- Compatible with iOS 17+

This is a **task registry**, not a task executor.

***

# Mental Models

### You gain:

- Explicit ownership and lifetime

- Predictable teardown

- Clear ownership

- Easy debugging

- Honest async behavior

### You give up:

- Magical background work

- Implicit cancellation

- Hidden concurrency

- “Just works” illusions


## Swift Concurrency

### **Store**

- Is `@MainActor`

- All state mutation is serialized and predictable


### **Effects**

- Run off the MainActor

- Must be concurrency-safe

- Must cooperate with cancellation


### **Services Used in Effects**

Services must be either:

- Actor-isolated

- Thread-safe

- Immutable

- Or explicitly documented as safe

***


## Effect Cancellation

Cancellation is **cooperative**.


### **Rules**

- Long-lived effects must check:

  - `Task.isCancelled`

  - or call `Task.checkCancellation()`

- Effects must exit promptly when cancelled

- Store deallocation cancels all effects with `.store` ownership


### **What Happens on Violation**

- Actions sent after Store deinit trigger an assertion

- The action is dropped

- The app does not crash

This is intentional and educational.



### Fire-and-Forget Effects

Fire-and-forget is supported explicitly.

Rule:
If the Store doesn’t own it, the Store doesn’t manage it.

Long-lived work belongs in:
- Actors
- Services
- Application-scoped managers

The Store should never silently leak work.


### **Effect IDs & Replacement**

- Effects with the same `id` replace previous ones

- Previous task is cancelled before the new one starts

- Enables patterns like:

  - Search debouncing

  - Polling replacement

  - Request restart

***

## Cross-Feature Communication Patterns

1. Stateful Services  
   Shared durable state (downloads, auth, cache)

2. Event Streams  
   Broadcast intent (notifications, publishers)

3. Command-Style Services  
   Write-only side effects (analytics, logging)

4. Coordinators (Rare)  
   Explicit flow orchestration

Implicit communication is a smell.

***

# SwiftUI Integration

SwiftUI requires two-way bindings.  
This architecture remains one-way.

### Solution:

- SwiftUI bindings adapt UI changes into actions
- State remains the single source of truth

### Observation Model:

- `Store` is `@Observable`
- `State` is also `Observable` (reference type) so mutations trigger SwiftUI updates

### Binding Model:

- SwiftUI bindings are created via `bind(_:)` in `Store+Bindable`
- Binding writes update `state` directly, while reads stay in sync

### Example:

```swift
struct FeatureState {
    var title = ""
}

@State private var store = Store<FeatureState, FeatureAction>(
    initialState: FeatureState(),
    reducer: featureReducer
)

var body: some View {
    TextField("Title", text: $store.bind(\.title))
    Button("Increment") { store.send(.increment) }
}
```

### Mental model:

- SwiftUI wants two-way bindings.
- Reducers want one-way data flow.
- Adapt — don’t compromise.

***

## Scoped Stores

Scoped stores project a parent store into a child domain.

- **No effect execution** in scoped stores
- Effects are always run by the **root store**
- Scoped stores forward actions to the parent
- Scoped stores derive state from parent state

```swift
let childStore = store.scope(
    state: { $0.childState },
    action: { .child($0) }
)
```

***

## Known Constraints (By Design)

- Reducers return exactly **one Effect**

  - No built-in effect composition (yet)

- Cancellation is runtime-enforced, not compile-time

- Developers must understand Swift Concurrency basics

These are **conscious tradeoffs**, not oversights.


## **Future Evolution (Non-Goals for v1)**

These may be added later **without changing the core model**:

- Effect combinators (`merge`, `sequence`)


- Structured DI helpers

- Effect cancellation trees

- Debug tooling

The current design leaves room for all of these.


***


## Summary

This architecture prioritizes:

- Clarity over cleverness

- Explicitness over magic

- Discipline over false safety

If you understand:

- Swift Concurrency

- Cancellation

- Ownership

Then this architecture will scale with you — not against you.
