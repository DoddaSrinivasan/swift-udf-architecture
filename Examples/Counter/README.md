# Counter example

One store-driven counter (`+` / `−`), one shared `CounterFeature`, three frontends. This is the
payoff of the WebAssembly work: the same `State` / `Action` / `Reducer` drives a browser UI and a
SwiftUI UI unchanged.

```
Sources/
├── CounterFeature/   shared State/Action/Reducer (pure, wasm-safe)
├── CounterWeb/       exports the Store to JS via BridgeJS (@JS); the HTML owns the UI
└── CounterUI/        SwiftUI CounterView + #Preview
```

This is a **separate package** (path-dependency on the repo root), so the root package's
`swift build` / `swift test` are unaffected.

## Web (WebAssembly)

Requires the wasm SDK matching the toolchain exactly (`swift-6.4.0-RELEASE_wasm`).

Browser:

```sh
WASM=1 swift package --swift-sdk swift-6.4.0-RELEASE_wasm --allow-writing-to-package-directory \
  js --default-platform browser --use-cdn
cp index.html .build/plugins/PackageToJS/outputs/Package/
cd .build/plugins/PackageToJS/outputs/Package && python3 -m http.server 8099
```

Then open <http://localhost:8099/index.html> and click `+` / `−`.

`CounterWeb` exports `CounterStore` to JavaScript with BridgeJS (the `@JS` macro from
JavaScriptKit); the buttons and count live in `index.html`, and JS calls `increment()` /
`decrement()` / `value()` on the Swift store — no Swift code touches the DOM. This is why the target
enables `.enableExperimentalFeature("Extern")` and the `BridgeJS` build-tool plugin.

- BridgeJS is **experimental** — its maintainers note the API may change.
- The build generates `bridge-js.d.ts` (TypeScript types for the exported store) in the output dir.
- `WASM=1` drops the library's skipstone plugin, which keeps Foundation and ~40 MB of ICU data out of
  the `.wasm`.
- `--use-cdn` is mandatory for the browser — without it the generated glue imports a bare specifier
  the browser can't resolve, and the `.wasm` silently never loads.
- Packaging wipes the output directory, so re-copy `index.html` after every build.

## iOS / macOS

`CounterUI` is a SwiftUI view, not a standalone app. Compile it, or open the package in Xcode and use
the `CounterView` preview:

```sh
SKIP_DYNAMIC_LIBRARIES=1 swift build --target CounterUI
```

## Android

Deferred. The same `CounterView` reaches Android through Skip: place it in a SkipApp (Xcode + Gradle)
and run `skip export`. The shared `CounterFeature` needs no change — Skip transpiles it to Kotlin
alongside the view.
