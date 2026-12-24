#if canImport(SwiftUI) && !os(Android)
import SwiftUI
import UDFArchitecture

struct SearchView: View {
    @State private var store: Store<SearchState, SearchAction>

    init(api: some SearchAPI) {
        _store = State(
            initialValue: Store(
                initialState: SearchState(),
                reducer: makeSearchReducer(
                    api: api,
                    debounce: { try await Task.sleep(for: .milliseconds(300)) }
                )
            )
        )
    }

    var body: some View {
        List {
            // Every keystroke is sent, because the reducer does the debouncing.
            TextField("Search", text: store.binding(\.query, send: { .queryChanged($0) }))

            if store.isLoading {
                ProgressView()
            }
            if store.didFail {
                Text("Search failed")
            }

            Section("Results") {
                ForEach(store.results, id: \.self) { Text($0) }
            }

            Section("Trending") {
                ForEach(store.trendingTerms, id: \.self) { term in
                    Button(term) { store.send(.queryChanged(term)) }
                }
            }
        }
        .onAppear { store.send(.appeared) }
        .onDisappear { store.send(.disappeared) }
    }
}
#endif
