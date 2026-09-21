# Counter example

One store-driven counter (`+` / `−`), one shared `CounterFeature`, three frontends. This is the
payoff of the WebAssembly work: the same `State` / `Action` / `Reducer` drives a browser UI and a
SwiftUI UI unchanged.

```
Sources/
├── CounterFeature/   shared State/Action/Reducer (pure, wasm-safe)
├── CounterWeb/       executable: DOM via JavaScriptKit, drives the Store
└── CounterUI/        SwiftUI CounterView + #Preview
```

This is a **separate package** (path-dependency on the repo root), so the root package's
`swift build` / `swift test` are unaffected.

## Web (WebAssembly)

Requires the wasm SDK matching the toolchain exactly (`swift-6.3.3-RELEASE_wasm`).

Browser:

```sh
swift package --swift-sdk swift-6.3.3-RELEASE_wasm --allow-writing-to-package-directory \
  js --default-platform browser --use-cdn
cp index.html .build/plugins/PackageToJS/outputs/Package/
cd .build/plugins/PackageToJS/outputs/Package && python3 -m http.server 8099
```

Then open <http://localhost:8099/index.html> and click `+` / `−`.

- `--use-cdn` is mandatory for the browser — without it the generated glue imports a bare specifier
  the browser can't resolve, and the `.wasm` silently never loads.
- Packaging wipes the output directory, so re-copy `index.html` after every build.

## iOS / macOS

`CounterUI` is a SwiftUI view, not a standalone app. Compile it, or open the package in Xcode and use
the `CounterView` preview:

```sh
swift build --target CounterUI
```

## Android

Deferred. The same `CounterView` reaches Android through Skip: place it in a SkipApp (Xcode + Gradle)
and run `skip export`. The shared `CounterFeature` needs no change — Skip transpiles it to Kotlin
alongside the view.
