import Observation
import UDFArchitecture

@Observable
final class SearchState {
    var query = ""
    var results: [String] = []
    var isLoading = false
    var didFail = false
    var trendingTerms: [String] = []
}

enum SearchAction: Sendable {
    case appeared
    case disappeared
    case trendingTermsChanged([String])
    case queryChanged(String)
    case resultsLoaded([String])
    case searchFailed
}

protocol SearchAPI: Sendable {
    func search(_ query: String) async throws -> [String]
    func trendingTerms() -> AsyncStream<[String]>
}

private enum SearchEffectId {
    case search
    case trendingTerms
}

func makeSearchReducer(
    api: some SearchAPI,
    debounce: @escaping @Sendable () async throws -> Void
) -> Reducer<SearchState, SearchAction> {
    Reducer { state, action in
        switch action {
        case .appeared:
            return .async(id: SearchEffectId.trendingTerms) { send in
                for await terms in api.trendingTerms() {
                    await send(.trendingTermsChanged(terms))
                }
            }

        case .disappeared:
            return .cancel(id: SearchEffectId.trendingTerms)

        case let .trendingTermsChanged(terms):
            state.trendingTerms = terms
            return .none

        case let .queryChanged(query):
            state.query = query
            state.isLoading = true
            state.didFail = false
            // The fixed id makes each new query cancel the previous search, which is what turns the
            // delay into a debounce.
            return .async(id: SearchEffectId.search) { send in
                do {
                    try await debounce()
                    let results = try await api.search(query)
                    await send(.resultsLoaded(results))
                } catch {
                    // A replaced search can throw too, but sends from a cancelled effect are dropped,
                    // so only a real failure is reported.
                    await send(.searchFailed)
                }
            }

        case let .resultsLoaded(results):
            state.results = results
            state.isLoading = false
            return .none

        case .searchFailed:
            state.isLoading = false
            state.didFail = true
            return .none
        }
    }
}
